class ReturnProcessingService
  class ReturnError < StandardError; end

  # Breakage claims need proof: a damaged or chipped item must come with photos.
  DAMAGE_REASONS = { "Damaged item received" => "damaged", "Defective / chipped ceramic" => "defective" }.freeze
  MAX_PHOTOS = 5

  def self.create_request!(order:, account:, reason:, items_params: [], comments: nil, images: [])
    raise ReturnError, "Order is not eligible for return (7-day return window or invalid status)" unless order.can_be_returned?
    raise ReturnError, "Please tell us why you are returning this order" if reason.to_s.strip.length < 3
    raise ReturnError, "A return request is already open for this order" if order.return_requests.where(status: %w[requested approved pickup_scheduled received]).exists?

    photos = Array(images).reject(&:blank?)
    raise ReturnError, "You can upload up to #{MAX_PHOTOS} photos." if photos.size > MAX_PHOTOS
    damage_condition = DAMAGE_REASONS[reason.to_s.strip]
    raise ReturnError, "Please upload at least one clear photo of the damaged item and its packaging." if damage_condition && photos.empty?

    request = ActiveRecord::Base.transaction do
      order.lock!
      req = ReturnRequest.create!(
        order: order,
        account: account,
        reason: reason,
        comments: comments,
        status: "requested",
        inspection_status: "pending"
      )
      req.images.attach(photos) if photos.present?

      selected = Array(items_params).reject { |e| e[:order_item_id].blank? }
      if selected.empty?
        order.order_items.each do |oi|
          next if oi.returnable_quantity <= 0

          req.return_items.create!(
            order_item: oi,
            quantity: oi.returnable_quantity,
            condition: damage_condition || "unopened",
            refund_amount: refund_for(oi, oi.returnable_quantity)
          )
        end
      else
        selected.each do |entry|
          oi = order.order_items.find(entry[:order_item_id])
          qty = entry[:quantity].to_i
          raise ReturnError, "Invalid return quantity for #{oi.product_name}" if qty <= 0 || qty > oi.returnable_quantity

          condition = damage_condition || entry[:condition].presence || "unopened"
          raise ReturnError, "Invalid item condition" unless ReturnItem::CONDITIONS.include?(condition)

          req.return_items.create!(
            order_item: oi,
            quantity: qty,
            condition: condition,
            refund_amount: refund_for(oi, qty)
          )
        end
      end

      raise ReturnError, "No returnable items selected" if req.return_items.empty?

      total_refund = req.return_items.sum(:refund_amount).round(2)
      req.update!(refund_amount: total_refund)
      order.update_status!("return_requested", notes: "Return #{req.return_number} requested: #{reason}", created_by: account)
      req
    end

    NotificationService.notify(
      account: account,
      event_type: "return_requested",
      title: "Return #{request.return_number} Submitted",
      message: "We received your return request for Order ##{order.order_number} (#{reason}). We will review it shortly.",
      notifiable: order,
      action_url: "/returns",
      idempotency_key: "return_requested_#{request.id}"
    )
    AlertService.notify(
      title: "New Return Request #{request.return_number}",
      message: "Customer #{account.full_name.presence || account.email} requested a return on Order ##{order.order_number}: #{reason}",
      severity: "info",
      context: { return_number: request.return_number, order_number: order.order_number }
    )
    request
  end

  # What the customer actually paid per unit (after coupon/automatic discounts, including GST),
  # multiplied by the quantity being returned. Delivery charges are not refunded.
  def self.refund_for(order_item, qty)
    return 0.to_d if order_item.quantity.to_i <= 0

    per_unit = order_item.paid_amount.to_d / order_item.quantity.to_d
    (per_unit * qty).round(2)
  end

  def self.approve!(return_request:, admin:)
    ActiveRecord::Base.transaction do
      return_request.update!(status: "approved", reviewed_by: admin, approved_at: Time.current)
      return_request.order.update_status!("return_approved", notes: "Return #{return_request.return_number} approved", created_by: admin)
    end
    BookReturnPickupJob.perform_later(return_request.id) if ShiprocketService.credentials_configured? || ENV["SHIPROCKET_MOCK"] == "true"
    NotificationService.notify(
      account: return_request.account,
      event_type: "return_approved",
      title: "Return #{return_request.return_number} Approved",
      message: "Your return request for Order ##{return_request.order.order_number} has been approved.",
      notifiable: return_request.order,
      action_url: "/orders/#{return_request.order.order_number}"
    )
    return_request
  end

  def self.reject!(return_request:, admin:, reason:)
    ActiveRecord::Base.transaction do
      return_request.update!(status: "rejected", reviewed_by: admin, inspection_notes: reason)
      return_request.order.update_status!("return_rejected", notes: "Return #{return_request.return_number} rejected: #{reason}", created_by: admin)
    end
    NotificationService.notify(
      account: return_request.account,
      event_type: "return_rejected",
      title: "Return #{return_request.return_number} Rejected",
      message: "Your return request was not approved: #{reason}",
      notifiable: return_request.order,
      action_url: "/orders/#{return_request.order.order_number}"
    )
    return_request
  end

  def self.mark_received!(return_request:, admin:)
    ActiveRecord::Base.transaction do
      return_request.update!(status: "received", received_at: Time.current)
      return_request.order.update_status!("returned", notes: "Returned package #{return_request.return_number} received at warehouse", created_by: admin)
    end
    NotificationService.notify(
      account: return_request.account,
      event_type: "return_received",
      title: "Returned Item Received (#{return_request.return_number})",
      message: "We have received your returned package and will inspect it shortly.",
      notifiable: return_request.order,
      action_url: "/orders/#{return_request.order.order_number}"
    )
    return_request
  end

  # Never auto-restock without explicit inspection disposition!
  def self.inspect_and_process!(return_request:, admin:, item_dispositions:, inspection_notes: nil, issue_refund: true)
    ActiveRecord::Base.transaction do
      dispositions = []
      item_dispositions.each do |entry|
        ri = return_request.return_items.find(entry[:return_item_id])
        disp = entry[:disposition].to_s
        raise ReturnError, "Invalid disposition #{disp}" unless ReturnItem::DISPOSITIONS.include?(disp) && disp != "pending"

        ri.update!(disposition: disp)
        oi = ri.order_item
        oi.update!(returned_quantity: oi.returned_quantity + ri.quantity)
        dispositions << disp

        if disp == "restock" && oi.variant
          InventoryService.adjust_stock!(
            variant: oi.variant,
            delta: ri.quantity,
            movement_type: "return_restock",
            reason: "Restocked after inspection (#{return_request.return_number})",
            actor: admin,
            order: return_request.order
          )
        elsif disp == "damaged" && oi.variant
          # Log damaged inspection without adding to sellable stock
          StockMovement.create!(
            variant: oi.variant,
            product: oi.product,
            order: return_request.order,
            actor: admin,
            movement_type: "damaged",
            quantity_change: 0,
            previous_stock: oi.variant.stock_quantity,
            new_stock: oi.variant.stock_quantity,
            reason: "Returned item inspected as damaged (#{return_request.return_number})"
          )
        end
      end

      overall = dispositions.uniq.size == 1 ? dispositions.first : "mixed"
      return_request.update!(
        status: "inspected",
        inspection_status: overall,
        inspection_notes: inspection_notes,
        inspected_at: Time.current,
        reviewed_by: admin
      )
    end

    # Refund only after the inspection is committed: the gateway call must not run inside a DB transaction.
    if issue_refund && return_request.refund_amount.to_d > 0 && return_request.order.reload.can_be_refunded?
      RefundService.issue_refund!(
        order: return_request.order,
        amount: [ return_request.refund_amount.to_d, RefundService.refundable_balance(return_request.order) ].min,
        reason: "Return #{return_request.return_number} (#{return_request.reason})",
        admin: admin,
        return_request: return_request
      )
      return_request.update!(status: "refunded", refunded_at: Time.current)
    else
      NotificationService.notify(
        account: return_request.account,
        event_type: "return_inspected",
        title: "Return #{return_request.return_number} Inspection Complete",
        message: "Inspection for your returned items on Order ##{return_request.order.order_number} is complete (#{return_request.inspection_status.humanize}).",
        notifiable: return_request.order,
        action_url: "/returns",
        idempotency_key: "return_inspected_#{return_request.id}"
      )
    end
    return_request
  end
end
