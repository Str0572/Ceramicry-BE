require "csv"

ActiveAdmin.register ShiprocketShipment do
  menu parent: "Shipping & Serviceability", label: "Shiprocket Shipments", priority: 1
  actions :index, :show

  includes :order

  scope :all, default: true
  scope("Pending AWB") { |s| s.where(awb_code: [ nil, "" ]) }
  scope("Pickup Pending") { |s| s.where.not(awb_code: [ nil, "" ]).where(pickup_status: [ nil, "failed" ]) }
  scope("In Transit") { |s| s.where(status: %w[picked_up shipped in_transit reached_destination_hub]) }
  scope("Out for Delivery") { |s| s.where(status: "out_for_delivery") }
  scope("Delivered") { |s| s.where(status: "delivered") }
  scope("NDR Pending") { |s| s.where(status: %w[ndr_pending delivery_failed]) }
  scope("RTO") { |s| s.where(status: %w[rto_initiated rto_in_transit rto_delivered]) }
  scope("Cancelled") { |s| s.where(status: "cancelled") }
  scope("With Errors") { |s| s.where("last_error IS NOT NULL OR pickup_error IS NOT NULL") }

  filter :order_order_number, as: :string, label: "Order Number"
  filter :awb_code
  filter :courier_name
  filter :status, as: :select, collection: -> { ShiprocketShipment::STATUSES }
  filter :pickup_status
  filter :order_payment_method, as: :select, collection: -> { Order.payment_methods.keys }
  filter :created_at

  index do
    selectable_column
    id_column
    column("Order") { |s| link_to s.order.order_number, admin_order_path(s.order) }
    column("Customer") { |s| s.order.shipping_address&.name || s.order.account&.full_name }
    column("Payment") { |s| s.order.payment_method&.humanize }
    column :sr_order_id
    column :sr_shipment_id
    column :awb_code
    column :courier_name
    column :status do |s|
      status_tag(s.status || "created")
    end
    column :pickup_status do |s|
      status_tag(s.pickup_status || "pending")
    end
    column("Est / Actual Cost") do |s|
      "₹#{s.estimated_shipping_cost || '-'} / ₹#{s.actual_shipping_cost || '-'}"
    end
    column :last_synced_at
    actions
  end

  csv do
    column(:id)
    column("Order Number") { |s| s.order.order_number }
    column("Payment Method") { |s| s.order.payment_method }
    column :sr_order_id
    column :sr_shipment_id
    column :awb_code
    column :courier_name
    column :status
    column :pickup_status
    column :pickup_scheduled_date
    column :estimated_shipping_cost
    column :actual_shipping_cost
    column :last_shiprocket_status
    column :last_synced_at
    column :created_at
  end

  show do
    order = resource.order

    attributes_table do
      row("Order") { link_to order.order_number, admin_order_path(order) }
      row("Order Status") { status_tag order.status }
      row("Payment Method") { order.payment_method&.humanize }
      row("Shipping Destination") { order.shipping_address_full }
      row :sr_order_id
      row :sr_shipment_id
      row :awb_code
      row :courier_company_id
      row :courier_name
      row :status do
        status_tag(resource.status || "created")
      end
      row :last_shiprocket_status
      row :awb_assigned_at
      row :pickup_status do
        status_tag(resource.pickup_status || "pending")
      end
      row :pickup_scheduled_date
      row :pickup_confirmed_at
      row :pickup_token_number
      row :pickup_error
      row :picked_up_at
      row :delivered_at
      row :rto_initiated_at
      row :rto_delivered_at
      row :rto_reason
      row :rto_verified_at
      row :estimated_delivery_date
      row :estimated_shipping_cost
      row :actual_shipping_cost
      row("Cost Variance") { resource.shipping_cost_variance ? "₹#{resource.shipping_cost_variance}" : "-" }
      row :last_error
      row :last_synced_at
      row("Tracking URL") do
        link_to(resource.tracking_url, resource.tracking_url, target: "_blank", rel: "noopener") if resource.tracking_url.present?
      end
    end

    if resource.awb_code.blank? && resource.status != "cancelled"
      panel "Courier Serviceability & AWB Assignment" do
        couriers = []
        serviceability_error = nil
        if params[:check_couriers] == "1"
          begin
            svc = ShiprocketFulfillmentService.check_order_serviceability(order: order)
            couriers = svc[:couriers] || []
            serviceability_error = "No couriers available for pincode #{order.shipping_address&.pincode}" if couriers.empty?
          rescue => e
            serviceability_error = e.message
          end
        end

        div style: "margin-bottom: 12px;" do
          link_to "Fetch Live Courier Options from Shiprocket", admin_shiprocket_shipment_path(resource, check_couriers: "1"), class: "button"
        end

        if serviceability_error.present?
          para serviceability_error, style: "color: #b91c1c; font-weight: 600;"
        end

        if couriers.any?
          table_for couriers do
            column("Courier") { |c| c[:courier_name] }
            column("Courier ID") { |c| c[:courier_company_id] }
            column("Freight / Rate") { |c| c[:rate] ? "₹#{c[:rate]}" : "-" }
            column("ETA Days") { |c| c[:estimated_delivery_days] || "-" }
            column("ETD") { |c| c[:etd] || "-" }
            column("COD") { |c| c[:cod_available] ? "Yes" : "No" }
            column("Rating") { |c| c[:rating] || "-" }
            column("Select") do |c|
              link_to "Assign This Courier",
                      assign_awb_admin_shiprocket_shipment_path(resource, courier_id: c[:courier_company_id]),
                      method: :post,
                      class: "button"
            end
          end
        else
          div do
            link_to "Auto-Assign Recommended Courier & AWB",
                    assign_awb_admin_shiprocket_shipment_path(resource),
                    method: :post,
                    class: "button"
          end
        end
      end
    end

    panel "Shipping Documents & Pickup" do
      div style: "display: flex; gap: 10px; flex-wrap: wrap; margin-bottom: 12px;" do
        if resource.awb_code.present? && resource.pickup_status != "scheduled" && resource.status != "cancelled"
          span link_to("Request Pickup", request_pickup_admin_shiprocket_shipment_path(resource), method: :post, class: "button")
        end
        if resource.awb_code.present?
          span link_to("Generate Label", generate_doc_admin_shiprocket_shipment_path(resource, doc_type: "label"), method: :post, class: "button")
          span link_to("Generate Manifest", generate_doc_admin_shiprocket_shipment_path(resource, doc_type: "manifest"), method: :post, class: "button")
        end
        span link_to("Generate Shiprocket Invoice", generate_doc_admin_shiprocket_shipment_path(resource, doc_type: "invoice"), method: :post, class: "button")
      end

      attributes_table_for resource do
        row("Shipping Label") { link_to("Download Label", resource.label_url, target: "_blank", rel: "noopener") if resource.label_url.present? }
        row("Manifest") { link_to("Download Manifest", resource.manifest_url, target: "_blank", rel: "noopener") if resource.manifest_url.present? }
        row("Shiprocket Invoice") { link_to("Download Invoice", resource.invoice_url, target: "_blank", rel: "noopener") if resource.invoice_url.present? }
      end
    end

    panel "Tracking Events History" do
      table_for resource.shipment_tracking_events.recent do
        column :event_time
        column :sr_status
        column :normalized_status do |ev|
          status_tag(ev.normalized_status || "event")
        end
        column :location
        column :description
        column :source
      end
    end
  end

  action_item :sync_tracking, only: :show, if: -> { resource.awb_code.present? || resource.sr_shipment_id.present? } do
    link_to "Sync Tracking Now", sync_tracking_admin_shiprocket_shipment_path(resource), method: :post
  end

  action_item :cancel_shipment, only: :show, if: -> { resource.status != "cancelled" && resource.order.can_be_cancelled? } do
    link_to "Cancel Shiprocket Shipment", cancel_shipment_admin_shiprocket_shipment_path(resource), method: :post, data: { confirm: "Cancel shipment on Shiprocket?" }
  end

  member_action :assign_awb, method: :post do
    ShiprocketFulfillmentService.assign_awb!(
      shiprocket_shipment: resource,
      courier_id: params[:courier_id].presence,
      actor: current_admin_user
    )
    redirect_to resource_path, notice: "AWB assigned successfully (#{resource.reload.awb_code})."
  rescue => e
    redirect_to resource_path, alert: "AWB assignment failed: #{e.message}"
  end

  member_action :request_pickup, method: :post do
    ShiprocketFulfillmentService.request_pickup!(shiprocket_shipment: resource, actor: current_admin_user)
    redirect_to resource_path, notice: "Pickup requested successfully."
  rescue => e
    redirect_to resource_path, alert: "Pickup request failed: #{e.message}"
  end

  member_action :generate_doc, method: :post do
    url = ShiprocketFulfillmentService.generate_document!(
      shiprocket_shipment: resource,
      type: params[:doc_type],
      actor: current_admin_user
    )
    redirect_to resource_path, notice: "#{params[:doc_type].to_s.humanize} generated: #{url}"
  rescue => e
    redirect_to resource_path, alert: "Document generation failed: #{e.message}"
  end

  member_action :sync_tracking, method: :post do
    ShiprocketSyncShipmentStatusJob.perform_now(resource.id)
    redirect_to resource_path, notice: "Shiprocket tracking synchronized."
  rescue => e
    redirect_to resource_path, alert: "Tracking sync failed: #{e.message}"
  end

  member_action :cancel_shipment, method: :post do
    ShiprocketFulfillmentService.cancel_shipment!(shiprocket_shipment: resource, actor: current_admin_user)
    redirect_to resource_path, notice: "Shiprocket shipment cancelled."
  rescue => e
    redirect_to resource_path, alert: "Cancel failed: #{e.message}"
  end
end
