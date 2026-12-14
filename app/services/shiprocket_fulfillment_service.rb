class ShiprocketFulfillmentService
  class FulfillmentError < StandardError; end

  class << self
    def create_shipment!(order:, actor: nil, courier_id: nil, auto_assign_awb: true, check_serviceability_first: false)
      raise FulfillmentError, "Order is required" unless order
      raise FulfillmentError, "Order #{order.order_number} is not eligible for shipment in status '#{order.status}'" unless order.can_be_shipped?

      validate_order_for_shipment!(order)

      sr_shipment = nil
      est_cost = nil
      est_delivery_at = nil

      if check_serviceability_first && ShiprocketService.credentials_configured? && !Rails.env.test?
        svc = check_order_serviceability(order: order)
        if svc && !svc[:available]
          raise FulfillmentError, "Destination pincode #{order.shipping_address.pincode} is not serviceable by Shiprocket"
        end
        if svc && svc[:available]
          selected = courier_id.present? ? svc[:couriers].find { |c| c[:courier_company_id].to_s == courier_id.to_s } : svc[:couriers].first
          est_cost = selected&.dig(:rate)
          est_delivery_at = parse_etd(selected&.dig(:etd), selected&.dig(:estimated_delivery_days))
        end
      end

      order.with_lock do
        raise FulfillmentError, "Shiprocket shipment already exists for Order ##{order.order_number}" if order.shiprocket_shipment.present?

        service = ShiprocketService.new
        order_data, _raw_data = service.create_order_for(order)

        sr_order_id = order_data["order_id"] || order_data["orderid"]
        sr_shipment_id = order_data["shipment_id"] || order_data.dig("shipments", 0, "id")
        raise FulfillmentError, "Shiprocket did not return shipment_id" if sr_shipment_id.blank?

        sr_shipment = order.create_shiprocket_shipment!(
          sr_order_id: sr_order_id,
          sr_shipment_id: sr_shipment_id,
          status: "created",
          last_shiprocket_status: order_data["status"].presence || "NEW",
          estimated_shipping_cost: est_cost,
          estimated_delivery_date: est_delivery_at,
          last_synced_at: Time.current,
          raw_order_response: order_data
        )

        order.update!(
          shipping_cost_estimated: est_cost,
          estimated_delivery: est_delivery_at || order.estimated_delivery
        ) if est_cost.present? || est_delivery_at.present?

        shipment = order.shipments.create!(
          carrier: "shiprocket",
          status: "ready_to_ship",
          shiprocket_shipment: sr_shipment,
          shipping_cost: est_cost
        )
        order.order_items.each do |oi|
          next if oi.active_quantity <= 0
          shipment.shipment_items.create!(order_item: oi, quantity: oi.active_quantity)
        end

        AuditLog.record!(
          action: "shiprocket_order_created",
          resource: sr_shipment,
          actor: actor,
          after_data: { order_number: order.order_number, sr_order_id: sr_order_id, sr_shipment_id: sr_shipment_id }
        )
      end

      if auto_assign_awb && sr_shipment
        begin
          assign_awb!(shiprocket_shipment: sr_shipment, courier_id: courier_id, actor: actor)
        rescue => e
          sr_shipment.update!(last_error: "AWB assignment failed: #{e.message}")
          notify_admin_failure!(
            title: "Shiprocket AWB Assignment Failed for Order ##{order.order_number}",
            message: e.message,
            order: order,
            shiprocket_shipment: sr_shipment
          )
        end
      else
        NotificationService.notify(
          account: order.account,
          event_type: "shipment_created",
          title: "Shipment Created for Order ##{order.order_number}",
          message: "Your order is packed and shipment has been created with Shiprocket.",
          notifiable: order,
          action_url: "/orders/#{order.order_number}/track",
          idempotency_key: "shipment_created_#{order.id}_#{sr_shipment.id}"
        )
      end

      order.reload
    rescue ShiprocketService::Error => e
      notify_admin_failure!(
        title: "Shiprocket Shipment Creation Failed for Order ##{order&.order_number}",
        message: e.message,
        order: order
      )
      raise FulfillmentError, e.message
    end

    def assign_awb!(shiprocket_shipment:, courier_id: nil, actor: nil)
      raise FulfillmentError, "Shiprocket shipment record not found" unless shiprocket_shipment
      raise FulfillmentError, "AWB #{shiprocket_shipment.awb_code} is already assigned" if shiprocket_shipment.awb_code.present?

      order = shiprocket_shipment.order
      service = ShiprocketService.new
      courier_response = service.assign_courier(
        shiprocket_shipment.sr_shipment_id,
        courier_id: courier_id,
        order: order,
        shiprocket_shipment: shiprocket_shipment
      )

      data = courier_response.dig("response", "data") || {}
      awb_code = data["awb_code"].to_s.strip.presence
      if awb_code.blank?
        err = data["awb_assign_error"] || courier_response["message"] || "Shiprocket did not return AWB code"
        raise FulfillmentError, err
      end

      courier_company_id = data["courier_company_id"] || data["courier_id"] || courier_id
      courier_name = data["courier_name"].presence || "Assigned Courier"
      freight = data["freight_charges"]&.to_d

      shiprocket_shipment.update!(
        awb_code: awb_code,
        courier_company_id: courier_company_id.to_i.positive? ? courier_company_id.to_i : nil,
        courier_name: courier_name,
        awb_assigned_at: Time.current,
        status: "awb_assigned",
        last_shiprocket_status: courier_response["status"].to_s.presence || "AWB Assigned",
        actual_shipping_cost: freight.presence || shiprocket_shipment.actual_shipping_cost,
        last_error: nil,
        last_synced_at: Time.current,
        raw_courier_response: courier_response
      )

      order.shipments.where(shiprocket_shipment_id: shiprocket_shipment.id).update_all(
        courier_name: courier_name,
        awb_code: awb_code,
        tracking_url: shiprocket_shipment.tracking_url,
        status: "ready_to_ship",
        updated_at: Time.current
      )

      if order.cod_collection.present?
        order.cod_collection.update!(awb_code: awb_code, courier_name: courier_name)
      end

      if order.status == "confirmed"
        order.update_status!("processing", notes: "Shiprocket shipment created. AWB #{awb_code} (#{courier_name})", created_by: actor)
      else
        order.add_status_notes("Shiprocket AWB assigned: #{awb_code} (#{courier_name})", created_by: actor)
      end

      AuditLog.record!(
        action: "shiprocket_awb_assigned",
        resource: shiprocket_shipment,
        actor: actor,
        after_data: { awb_code: awb_code, courier_name: courier_name }
      )

      NotificationService.notify(
        account: order.account,
        event_type: "delivery_awb_generated",
        title: "Shipment Ready for Order ##{order.order_number}",
        message: "AWB #{awb_code} assigned via #{courier_name}.",
        notifiable: order,
        action_url: "/orders/#{order.order_number}/track",
        idempotency_key: "awb_generated_#{order.id}_#{awb_code}"
      )

      shiprocket_shipment
    rescue ShiprocketService::Error => e
      shiprocket_shipment&.update(last_error: e.message)
      notify_admin_failure!(
        title: "Shiprocket AWB Assignment Failed for Order ##{shiprocket_shipment&.order&.order_number}",
        message: e.message,
        order: shiprocket_shipment&.order,
        shiprocket_shipment: shiprocket_shipment
      )
      raise FulfillmentError, e.message
    end

    def request_pickup!(shiprocket_shipment:, actor: nil)
      raise FulfillmentError, "Shiprocket shipment not found" unless shiprocket_shipment
      raise FulfillmentError, "Assign AWB before requesting pickup" if shiprocket_shipment.awb_code.blank?

      order = shiprocket_shipment.order
      service = ShiprocketService.new
      res = service.generate_pickup(
        [ shiprocket_shipment.sr_shipment_id ],
        order: order,
        shiprocket_shipment: shiprocket_shipment
      )

      resp_data = res["response"].is_a?(Hash) ? res["response"] : {}
      scheduled_raw = resp_data["pickup_scheduled_date"] || res["pickup_scheduled_date"]
      scheduled_at = ShipmentTrackingEvent.parse_event_time(scheduled_raw) if scheduled_raw.present?
      token_no = resp_data["pickup_token_number"] || res["pickup_token_number"]

      next_status = ShiprocketStatusMapper.stale_transition?(shiprocket_shipment.status, "pickup_scheduled") ? shiprocket_shipment.status : "pickup_scheduled"

      shiprocket_shipment.update!(
        status: next_status,
        pickup_status: "scheduled",
        pickup_scheduled_date: scheduled_at,
        pickup_confirmed_at: Time.current,
        pickup_token_number: token_no.presence,
        pickup_error: nil,
        last_shiprocket_status: "Pickup Scheduled",
        last_synced_at: Time.current,
        raw_pickup_response: res
      )

      if order.status.in?(%w[confirmed processing packed])
        order.advance_to_status!("ready_to_ship", notes: "Pickup scheduled with #{shiprocket_shipment.courier_name}#{token_no.present? ? " (Token: #{token_no})" : ''}", created_by: actor)
      end

      NotificationService.notify(
        account: order.account,
        event_type: "delivery_pickup_scheduled",
        title: "Pickup Scheduled for Order ##{order.order_number}",
        message: "Courier #{shiprocket_shipment.courier_name.presence || 'Shiprocket'} (AWB: #{shiprocket_shipment.awb_code}) pickup is scheduled#{scheduled_at ? " for #{scheduled_at.in_time_zone('Asia/Kolkata').strftime('%d %b %Y')}" : ''}.",
        notifiable: order,
        action_url: "/orders/#{order.order_number}/track",
        idempotency_key: "pickup_scheduled_#{order.id}_#{shiprocket_shipment.id}"
      )

      AuditLog.record!(
        action: "shiprocket_pickup_requested",
        resource: shiprocket_shipment,
        actor: actor,
        after_data: { pickup_token_number: token_no, pickup_scheduled_date: scheduled_at }
      )

      shiprocket_shipment
    rescue ShiprocketService::Error => e
      shiprocket_shipment&.update(pickup_status: "failed", pickup_error: e.message)
      notify_admin_failure!(
        title: "Shiprocket Pickup Request Failed for Order ##{shiprocket_shipment&.order&.order_number}",
        message: e.message,
        order: shiprocket_shipment&.order,
        shiprocket_shipment: shiprocket_shipment
      )
      raise FulfillmentError, e.message
    end

    def generate_document!(shiprocket_shipment:, type:, actor: nil)
      raise FulfillmentError, "Shiprocket shipment not found" unless shiprocket_shipment
      order = shiprocket_shipment.order
      service = ShiprocketService.new

      url = case type.to_sym
      when :label
              res = service.generate_label([ shiprocket_shipment.sr_shipment_id ], order: order, shiprocket_shipment: shiprocket_shipment)
              u = res["label_url"].presence
              raise FulfillmentError, "Shiprocket did not return a label URL" unless u
              shiprocket_shipment.update!(label_url: u)
              u
      when :manifest
              res = service.generate_manifest([ shiprocket_shipment.sr_shipment_id ], order: order, shiprocket_shipment: shiprocket_shipment)
              u = res["manifest_url"].presence
              raise FulfillmentError, "Shiprocket did not return a manifest URL" unless u
              shiprocket_shipment.update!(manifest_url: u)
              u
      when :invoice
              res = service.print_invoice([ shiprocket_shipment.sr_order_id ], order: order, shiprocket_shipment: shiprocket_shipment)
              u = res["invoice_url"].presence
              raise FulfillmentError, "Shiprocket did not return an invoice URL" unless u
              shiprocket_shipment.update!(invoice_url: u)
              u
      else
              raise FulfillmentError, "Unsupported document type: #{type}"
      end

      AuditLog.record!(
        action: "shiprocket_document_generated",
        resource: shiprocket_shipment,
        actor: actor,
        after_data: { document_type: type.to_s, url: url }
      )
      url
    rescue ShiprocketService::Error => e
      raise FulfillmentError, e.message
    end

    def check_order_serviceability(order:)
      shipping = order.shipping_address
      raise FulfillmentError, "Order has no shipping address" unless shipping

      settings = BusinessSetting.current
      pickup_pin = settings.pincode
      raise FulfillmentError, "Business pickup pincode is not configured in Business Settings" if pickup_pin.blank?

      def_w = (settings.shiprocket_default_weight.presence || ENV.fetch("SHIPROCKET_DEFAULT_WEIGHT", 0.5)).to_f
      weight = order.order_items.includes(:variant).sum { |oi| (oi.variant&.weight.presence || def_w).to_f * oi.active_quantity }
      weight = [ weight, 0.5 ].max

      ShiprocketService.new.check_serviceability(
        pickup_pincode: pickup_pin,
        delivery_pincode: shipping.pincode,
        weight: weight,
        cod: order.cash_on_delivery?
      )
    end

    def apply_tracking_update!(shiprocket_shipment:, status_text:, event_id: nil, track_url: nil, event_time: nil, location: nil, activities: [], etd: nil, shipping_cost: nil, source: "webhook", raw_payload: {})
      order = shiprocket_shipment.order
      parsed_event_time = ShipmentTrackingEvent.parse_event_time(event_time)

      ActiveRecord::Base.transaction do
        shiprocket_shipment.lock!
        order.lock!

        # Record scan activity timeline idempotently
        Array(activities).each do |act|
          next unless act.is_a?(Hash)
          act_status = (act["sr-status-label"] || act["sr-status"] || act["status"] || act["activity"]).to_s.strip
          next if act_status.blank?

          ShipmentTrackingEvent.record_event!(
            order: order,
            shiprocket_shipment: shiprocket_shipment,
            awb_code: shiprocket_shipment.awb_code,
            sr_status_code: act["sr-status"] || act["status_code"],
            sr_status: act_status,
            normalized_status: ShiprocketStatusMapper.normalize(act["sr-status"] || act["status_code"], act_status),
            description: act["activity"].presence || act_status,
            location: act["location"],
            event_time: act["date"].presence || parsed_event_time,
            source: source,
            raw_payload: act
          )
        end

        normalized = ShiprocketStatusMapper.normalize(event_id, status_text)

        if status_text.present?
          ShipmentTrackingEvent.record_event!(
            order: order,
            shiprocket_shipment: shiprocket_shipment,
            awb_code: shiprocket_shipment.awb_code,
            sr_status_code: event_id,
            sr_status: status_text,
            normalized_status: normalized,
            description: status_text,
            location: location,
            event_time: parsed_event_time,
            source: source,
            raw_payload: raw_payload
          )
        end

        # Out-of-order protection: ignore older event timestamp if shipment already processed a newer event for an equal/higher state
        out_of_order = shiprocket_shipment.last_event_at.present? &&
                       parsed_event_time < shiprocket_shipment.last_event_at &&
                       ShiprocketStatusMapper.stale_transition?(shiprocket_shipment.status, normalized)

        shiprocket_shipment.tracking_url = track_url if track_url.present?
        shiprocket_shipment.last_synced_at = Time.current
        shiprocket_shipment.raw_tracking_response = raw_payload if source == "polling" && raw_payload.present?

        if etd.present?
          parsed_etd = parse_etd(etd, nil)
          if parsed_etd
            shiprocket_shipment.estimated_delivery_date = parsed_etd
            order.update!(estimated_delivery: parsed_etd) if order.estimated_delivery != parsed_etd
          end
        end

        if shipping_cost.present? && shipping_cost.to_d.positive?
          shiprocket_shipment.actual_shipping_cost = shipping_cost.to_d
          order.update!(shipping_cost_actual: shipping_cost.to_d)
        end

        unless out_of_order
          shiprocket_shipment.last_shiprocket_status = status_text if status_text.present?
          shiprocket_shipment.last_event_at = [ shiprocket_shipment.last_event_at, parsed_event_time ].compact.max

          if normalized.present? && !ShiprocketStatusMapper.stale_transition?(shiprocket_shipment.status, normalized)
            apply_normalized_state!(
              order: order,
              shiprocket_shipment: shiprocket_shipment,
              normalized: normalized,
              status_text: status_text,
              parsed_event_time: parsed_event_time
            )
          end
        end

        shiprocket_shipment.save!
      end

      OrderTrackingChannel.broadcast_order(order.reload)
      shiprocket_shipment
    end

    def submit_ndr_action!(ndr_record:, action:, comments: nil, deferred_date: nil, address: nil, phone: nil, actor: nil)
      raise FulfillmentError, "NDR record not found" unless ndr_record
      shipment = ndr_record.shiprocket_shipment
      order = ndr_record.order
      awb = ndr_record.awb_code.presence || shipment&.awb_code
      raise FulfillmentError, "AWB code is missing for NDR action" if awb.blank?

      res = ShiprocketService.new.submit_ndr_action(
        awb: awb,
        action: action,
        comments: comments,
        deferred_date: deferred_date,
        address: address,
        phone: phone,
        order: order,
        shiprocket_shipment: shipment
      )

      ndr_record.update!(
        status: action == "return" ? "rto_initiated" : "reattempt_scheduled",
        action_taken: action,
        action_payload: { comments: comments, deferred_date: deferred_date, address: address, phone: phone }.compact,
        action_status: "submitted",
        courier_response: res.is_a?(Hash) ? res : { response: res.to_s },
        action_submitted_at: Time.current,
        submitted_by: actor
      )

      order.log_activity!(
        activity_type: "ndr_action_submitted",
        description: "NDR action '#{action}' submitted to Shiprocket for AWB #{awb}",
        actor: actor,
        visible_to_customer: false,
        metadata: { ndr_record_id: ndr_record.id, action: action }
      )

      AuditLog.record!(
        action: "shiprocket_ndr_action_submitted",
        resource: ndr_record,
        actor: actor,
        after_data: { awb: awb, action: action, status: ndr_record.status }
      )

      ndr_record
    rescue ShiprocketService::Error => e
      ndr_record&.update(action_status: "failed", courier_response: { error: e.message })
      raise FulfillmentError, e.message
    end

    def verify_rto_inspection!(rto_inspection:, item_dispositions:, notes:, admin:)
      raise FulfillmentError, "RTO inspection not found" unless rto_inspection
      raise FulfillmentError, "RTO inspection already verified" if rto_inspection.status == "verified"

      order = rto_inspection.order
      shipment = rto_inspection.shiprocket_shipment

      ActiveRecord::Base.transaction do
        rto_inspection.lock!
        order.lock!

        results = []
        Array(item_dispositions).each do |entry|
          oi = order.order_items.find(entry[:order_item_id])
          qty = entry[:quantity].to_i
          disp = entry[:disposition].to_s
          raise FulfillmentError, "Invalid RTO disposition: #{disp}" unless RtoInspection::DISPOSITIONS.include?(disp)
          next if qty <= 0

          if disp == "restock" && oi.variant.present?
            InventoryService.adjust_stock!(
              variant: oi.variant,
              delta: qty,
              movement_type: "return_restock",
              reason: "RTO physical inspection verified restock for Order ##{order.order_number}",
              actor: admin,
              order: order
            )
          end

          results << {
            order_item_id: oi.id,
            product_name: oi.product_name_with_variant,
            quantity: qty,
            disposition: disp,
            notes: entry[:notes].to_s
          }
        end

        rto_inspection.update!(
          status: "verified",
          admin_user: admin,
          notes: notes,
          item_results: results,
          verified_at: Time.current
        )

        shipment&.update!(
          rto_verified_at: Time.current,
          rto_verification_notes: notes
        )

        order.log_activity!(
          activity_type: "rto_physically_verified",
          description: "RTO package physically verified by admin#{notes.present? ? ": #{notes}" : ''}",
          actor: admin,
          visible_to_customer: false,
          metadata: { rto_inspection_id: rto_inspection.id, results: results }
        )

        AuditLog.record!(
          action: "rto_inspection_verified",
          resource: rto_inspection,
          actor: admin,
          after_data: { order_number: order.order_number, results: results }
        )
      end

      rto_inspection
    end

    def cancel_shipment!(shiprocket_shipment:, actor: nil)
      raise FulfillmentError, "Shiprocket shipment not found" unless shiprocket_shipment
      order = shiprocket_shipment.order
      service = ShiprocketService.new

      if shiprocket_shipment.awb_code.present?
        service.cancel_awbs([ shiprocket_shipment.awb_code ], order: order, shiprocket_shipment: shiprocket_shipment)
      end
      if shiprocket_shipment.sr_order_id.present?
        service.cancel_orders([ shiprocket_shipment.sr_order_id ], order: order, shiprocket_shipment: shiprocket_shipment)
      end

      shiprocket_shipment.update!(
        status: "cancelled",
        cancelled_at: Time.current,
        last_shiprocket_status: "Cancelled"
      )
      order.shipments.where(shiprocket_shipment_id: shiprocket_shipment.id).update_all(status: "cancelled", updated_at: Time.current)
      order.update_status!("cancelled", notes: "Shipment cancelled via Shiprocket", created_by: actor) if order.can_be_cancelled?

      AuditLog.record!(
        action: "shiprocket_shipment_cancelled",
        resource: shiprocket_shipment,
        actor: actor,
        after_data: { order_number: order.order_number }
      )
      shiprocket_shipment
    rescue ShiprocketService::Error => e
      raise FulfillmentError, e.message
    end

    def notify_admin_failure!(title:, message:, order: nil, shiprocket_shipment: nil)
      AuditLog.record!(
        action: "shiprocket_integration_error",
        resource: shiprocket_shipment || order || BusinessSetting.current,
        after_data: { title: title, message: message, order_number: order&.order_number }
      )
      settings = BusinessSetting.current
      if settings.email_enabled? && (ENV["SMTP_API_KEY"].present? || ENV["SMTP_USERNAME"].present?) && settings.support_email.present?
        NotificationMailer.generic_notification(
          settings.support_email,
          "[Ceramicry Shiprocket Alert] #{title}",
          message
        ).deliver_later
      end
    rescue => e
      Rails.logger.warn("[ShiprocketAdminAlert] #{e.message}")
    end

    private

    def apply_normalized_state!(order:, shiprocket_shipment:, normalized:, status_text:, parsed_event_time:)
      shiprocket_shipment.status = normalized
      shiprocket_shipment.picked_up_at ||= parsed_event_time if normalized == "picked_up"
      shiprocket_shipment.delivered_at ||= parsed_event_time if normalized == "delivered"
      shiprocket_shipment.cancelled_at ||= parsed_event_time if normalized == "cancelled"
      shiprocket_shipment.rto_initiated_at ||= parsed_event_time if normalized == "rto_initiated"
      shiprocket_shipment.rto_delivered_at ||= parsed_event_time if normalized == "rto_delivered"
      shiprocket_shipment.rto_reason ||= status_text if normalized.start_with?("rto") && status_text.present?

      order.shipments.where(shiprocket_shipment_id: shiprocket_shipment.id).update_all(
        status: normalized,
        shipped_at: (normalized.in?(%w[picked_up shipped in_transit out_for_delivery delivered]) ? parsed_event_time : nil),
        delivered_at: (normalized == "delivered" ? parsed_event_time : nil),
        rto_at: (normalized == "rto_delivered" ? parsed_event_time : nil),
        ndr_notes: (normalized.in?(%w[ndr_pending delivery_failed]) ? status_text : nil),
        updated_at: Time.current
      )

      if normalized == "ndr_pending" || normalized == "delivery_failed"
        reason = status_text.presence || normalized.humanize
        attempts = order.ndr_attempts + 1
        order.update!(ndr_status: normalized, ndr_reason: reason, ndr_attempts: attempts)

        # Create/deduplicate NDR record for this attempt
        unless shiprocket_shipment.ndr_records.where("reported_at >= ?", 5.minutes.ago).where(ndr_reason: reason).exists?
          ndr = shiprocket_shipment.ndr_records.create!(
            order: order,
            awb_code: shiprocket_shipment.awb_code,
            courier_name: shiprocket_shipment.courier_name,
            attempt_number: attempts,
            ndr_reason: reason,
            status: "open",
            reported_at: parsed_event_time
          )
          notify_admin_failure!(
            title: "NDR Received for Order ##{order.order_number} (AWB #{shiprocket_shipment.awb_code})",
            message: "Reason: #{reason} (Attempt ##{attempts})",
            order: order,
            shiprocket_shipment: shiprocket_shipment
          )
          NotificationService.notify(
            account: order.account,
            event_type: "delivery_ndr_generated",
            title: "Delivery Attempt Update for Order ##{order.order_number}",
            message: "Courier reported: #{reason}. Please check your delivery details.",
            notifiable: order,
            action_url: "/orders/#{order.order_number}/track",
            idempotency_key: "ndr_#{order.id}_#{ndr.id}"
          )
        end

        if order.status.in?(%w[confirmed processing packed ready_to_ship])
          order.advance_to_status!("shipped", notes: "Dispatched before courier NDR update", created_by: nil)
        end
        order.update_status!(normalized, notes: "Reported by courier: #{reason}", created_by: nil) if order.status != normalized
      elsif normalized == "rto_delivered"
        if order.status.in?(%w[confirmed processing packed ready_to_ship])
          order.advance_to_status!("shipped", notes: "Dispatched before RTO delivery", created_by: nil)
        end
        unless order.status.in?(%w[rto_initiated rto_in_transit rto_delivered])
          order.update_status!("rto_initiated", notes: "RTO initiated (#{status_text})", created_by: nil)
        end
        order.update!(rto_status: "rto_delivered")
        order.update_status!("rto_delivered", notes: "RTO delivered back to seller (#{status_text})", created_by: nil) if order.status != "rto_delivered"
        # Create RTO inspection record requiring Admin physical verification before any inventory change!
        order.rto_inspections.find_or_create_by!(shiprocket_shipment: shiprocket_shipment) do |ri|
          ri.status = "pending_verification"
          ri.rto_reason = shiprocket_shipment.rto_reason.presence || status_text
        end
        shiprocket_shipment.ndr_records.open_cases.update_all(status: "rto_initiated", updated_at: Time.current)
      elsif normalized.start_with?("rto")
        if order.status.in?(%w[confirmed processing packed ready_to_ship])
          order.advance_to_status!("shipped", notes: "Dispatched before RTO update", created_by: nil)
        end
        order.update!(rto_status: normalized)
        if order.status != normalized
          order.update_status!(normalized, notes: "RTO update via Shiprocket: #{status_text}", created_by: nil)
        end
        order.rto_inspections.find_or_create_by!(shiprocket_shipment: shiprocket_shipment) do |ri|
          ri.status = "pending_verification"
          ri.rto_reason = shiprocket_shipment.rto_reason.presence || status_text
        end
        shiprocket_shipment.ndr_records.open_cases.update_all(status: "rto_initiated", updated_at: Time.current)
        notify_admin_failure!(
          title: "RTO Initiated for Order ##{order.order_number}",
          message: "Status: #{status_text}. Physical inspection will be required upon return.",
          order: order,
          shiprocket_shipment: shiprocket_shipment
        )
      else
        if normalized == "delivered"
          shiprocket_shipment.ndr_records.open_cases.update_all(status: "resolved", updated_at: Time.current)
          if order.cod_collection.present?
            order.cod_collection.update!(awb_code: shiprocket_shipment.awb_code, courier_name: shiprocket_shipment.courier_name)
          end
        end

        order_target = ShiprocketStatusMapper.to_order_status(normalized)
        if order_target && order.status != order_target
          begin
            order.advance_to_status!(
              order_target,
              notes: "Updated via Shiprocket: #{status_text.presence || normalized.humanize}",
              created_by: nil
            )
          rescue => e
            Rails.logger.error("Shiprocket status transition failed for order #{order.order_number}: #{e.message}")
          end
        end
      end
    end

    def validate_order_for_shipment!(order)
      addr = order.shipping_address
      raise FulfillmentError, "Order #{order.order_number} has no shipping address" unless addr
      raise FulfillmentError, "Destination pincode is invalid" unless addr.pincode.to_s.match?(/\A[0-9]{6}\z/)
      raise FulfillmentError, "Shipping phone number is missing" if addr.phone.blank?
      raise FulfillmentError, "Order has no active items to ship" unless order.order_items.any? { |oi| oi.active_quantity.positive? }
    end

    def parse_etd(etd_val, est_days)
      if etd_val.present?
        return Time.zone.parse(etd_val.to_s)
      elsif est_days.to_i.positive?
        return est_days.to_i.days.from_now.in_time_zone("Asia/Kolkata")
      end
      nil
    rescue ArgumentError
      nil
    end
  end
end
