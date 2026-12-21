ActiveAdmin.register Order do
  # Status, payment status, customer and addresses can only change through the
  # member actions below, so the state machine, inventory and invoice rules always run.
  permit_params :notes, :estimated_delivery, :shipping_cost_actual

  includes :account, :shiprocket_shipment, :shipping_address

  controller do
    def find_resource
      identifier = params[:id].to_s
      scoped_collection.find_by(order_number: identifier) || scoped_collection.find(identifier)
    end
  end

  index do
    selectable_column
    column :order_number do |order|
      link_to order.order_number, admin_order_path(order)
    end
    column :invoice_number
    column :account do |order|
      order.account ? link_to(order.account.full_name, admin_account_path(order.account)) : "-"
    end
    column :status do |order|
      status_tag order.status, class: order.status
    end
    column :shipment_status
    column :payment_method do |order|
      order.payment_method&.humanize
    end
    column :payment_status do |order|
      status_tag order.payment_status, class: order.payment_status
    end
    column("AWB / Courier") do |order|
      if order.shiprocket_shipment
        "#{order.shiprocket_shipment.awb_code.presence || 'Pending AWB'} (#{order.shiprocket_shipment.courier_name.presence || 'Shiprocket'})"
      else
        "-"
      end
    end
    column("Pincode") { |order| order.shipping_address&.pincode || "-" }
    column :total_amount do |order|
      number_to_currency(order.total_amount, unit: "₹", format: "%u %n", precision: 2)
    end
    column :created_at
    actions
  end

  show do
    attributes_table do
      row :order_number
      row :invoice_number
      row :invoice_issued_at
      row :account do |order|
        order.account ? link_to(order.account.full_name, admin_account_path(order.account)) : "-"
      end
      row :status do |order|
        status_tag order.status, class: order.status
      end
      row :shipment_status
      row :return_status
      row :refund_status
      row :payment_status do |order|
        status_tag order.payment_status, class: order.payment_status
      end
      row :payment_method do |order|
        order.payment_method&.humanize
      end
      row :subtotal do |order|
        number_to_currency(order.subtotal, unit: "₹", format: "%u %n", precision: 2)
      end
      row("GST Type / Place of Supply") { |order| "#{order.gst_type&.upcase} (#{order.place_of_supply})" }
      row("CGST / SGST / IGST") { |order| "₹#{order.cgst_amount} / ₹#{order.sgst_amount} / ₹#{order.igst_amount}" }
      row :tax_amount do |order|
        number_to_currency(order.tax_amount, unit: "₹", format: "%u %n", precision: 2)
      end
      row :shipping_amount do |order|
        number_to_currency(order.shipping_amount, unit: "₹", format: "%u %n", precision: 2)
      end
      row :discount_amount do |order|
        number_to_currency(order.discount_amount.to_d + order.automatic_discount_amount.to_d, unit: "₹", format: "%u %n", precision: 2)
      end
      row :total_amount do |order|
        number_to_currency(order.total_amount, unit: "₹", format: "%u %n", precision: 2)
      end
      row :shipping_address, &:shipping_address_full
      row :billing_address, &:billing_address_full
      row :notes
      row :ndr_status
      row :ndr_reason
      row :rto_status
      row :estimated_delivery
      row :shipped_at
      row :delivered_at
      row :cancelled_at
      row :proof_of_delivery do |order|
        if order.proof_of_delivery.attached?
          image_tag url_for(order.proof_of_delivery), size: "180x180"
        end
      end
      row :created_at
      row :updated_at
    end

    if order.shiprocket_shipment.present?
      panel "Shiprocket Shipment" do
        sr = order.shiprocket_shipment
        attributes_table_for sr do
          row("Shipment Record") { link_to "Open Full Shiprocket Console ##{sr.id}", admin_shiprocket_shipment_path(sr) }
          row :sr_order_id
          row :sr_shipment_id
          row :awb_code
          row :courier_name
          row :status do
            status_tag(sr.status || "created")
          end
          row :pickup_status do
            status_tag(sr.pickup_status || "pending")
          end
          row :pickup_scheduled_date
          row :last_shiprocket_status
          row :estimated_shipping_cost
          row :actual_shipping_cost
          row :last_error
          row :last_synced_at
          row("Tracking Link") do
            link_to sr.tracking_url, sr.tracking_url, target: "_blank", rel: "noopener" if sr.tracking_url.present?
          end
        end

        div style: "display: flex; gap: 8px; flex-wrap: wrap; margin-top: 10px;" do
          if sr.awb_code.blank? && sr.status != "cancelled"
            span link_to("Select Courier & Assign AWB", admin_shiprocket_shipment_path(sr, check_couriers: "1"), class: "button")
          end
          if sr.awb_code.present? && sr.pickup_status != "scheduled" && sr.status != "cancelled"
            span link_to("Request Pickup", request_pickup_admin_shiprocket_shipment_path(sr), method: :post, class: "button")
          end
          if sr.awb_code.present?
            span link_to("Generate Label", generate_doc_admin_shiprocket_shipment_path(sr, doc_type: "label"), method: :post, class: "button")
          end
          span link_to("Sync Tracking Now", sync_shipment_admin_order_path(resource), method: :post, class: "button")
        end
      end
    elsif order.can_be_shipped?
      panel "Shiprocket Fulfillment" do
        para "No Shiprocket shipment created yet for this order."
        div style: "display: flex; gap: 10px; flex-wrap: wrap;" do
          span link_to("Create Shiprocket Order & Assign AWB", create_shipment_now_admin_order_path(resource), method: :post, class: "button")
          span link_to("Create Shiprocket Order Only (Select Courier Later)", create_shipment_only_admin_order_path(resource), method: :post, class: "button")
        end
      end
    end

    panel "Shipments" do
      table_for order.shipments.recent do
        column :shipment_number
        column :carrier
        column :courier_name
        column :awb_code
        column :status
        column :shipped_at
        column :delivered_at
      end
    end

    panel "Order Items" do
      table_for order.order_items.includes(:product, :variant) do
        column :product do |item|
          link_to item.product.name, admin_product_path(item.product)
        end
        column :variant, &:variant_details
        column :hsn_code
        column :quantity
        column :cancelled_quantity
        column :returned_quantity
        column :status
        column :unit_price do |item|
          number_to_currency(item.unit_price, unit: "₹", format: "%u %n", precision: 2)
        end
        column :tax_amount do |item|
          number_to_currency(item.tax_amount, unit: "₹", format: "%u %n", precision: 2)
        end
        column :total_price do |item|
          number_to_currency(item.total_price, unit: "₹", format: "%u %n", precision: 2)
        end
      end
    end

    panel "Issue Refund (Ledger & Credit Note)" do
      if order.can_be_refunded?
        render inline: <<-ERB
          <%= form_with url: issue_refund_admin_order_path(resource), method: :post do |f| %>
            <div style="display: flex; gap: 10px; flex-wrap: wrap; align-items: center;">
              <%= number_field_tag :amount, resource.total_amount.to_f, step: "0.01", min: "1", required: true %>
              <%= text_field_tag :reason, nil, placeholder: "Refund reason (required)", required: true, style: "min-width: 260px;" %>
              <%= f.submit "Process Refund", data: { confirm: "Confirm issuing refund and credit note?" } %>
            </div>
          <% end %>
        ERB
      end

      if order.refunds.any?
        table_for order.refunds.recent do
          column :refund_number
          column :amount
          column :status
          column :reason
          column :processed_at
        end
      end
    end

    panel "Order Activity Timeline & Notes" do
      render inline: <<-ERB
        <%= form_with url: add_admin_note_admin_order_path(resource), method: :post do |f| %>
          <div style="display: flex; gap: 10px; align-items: center; margin-bottom: 12px;">
            <%= text_field_tag :note, nil, placeholder: "Add order note...", required: true, style: "min-width: 320px;" %>
            <label><%= check_box_tag :visible_to_customer, "1", false %> Visible to customer</label>
            <%= f.submit "Save Note" %>
          </div>
        <% end %>
      ERB

      table_for order.order_activities.recent do
        column :activity_type
        column :description
        column :visible_to_customer
        column("Actor", &:actor_name)
        column :created_at
      end
    end

    panel "Status History" do
      table_for order.order_statuses.includes(:created_by).recent do
        column :status do |st|
          status_tag st.status, class: st.status
        end
        column :notes
        column :created_by, &:created_by_name
        column :created_at
      end
    end
  end

  form do |f|
    f.inputs "Order Details" do
      li "Order #{f.object.order_number}: status #{f.object.status.humanize}, payment #{f.object.payment_status.humanize}. Use the action buttons on the order page to change status."
      f.input :shipping_cost_actual, hint: "Actual courier shipping expense for P&L"
      f.input :notes, as: :text
      f.input :estimated_delivery, as: :datetime_picker
    end
    f.actions
  end

  filter :order_number
  filter :invoice_number
  filter :account_email, as: :string, label: "Customer email"
  filter :status, as: :select, collection: -> { Order.statuses.keys.map { |s| [ s.humanize, s ] } }
  filter :shipment_status
  filter :payment_status, as: :select, collection: -> { Order.payment_statuses.keys.map { |s| [ s.humanize, s ] } }
  filter :payment_method, as: :select, collection: -> { Order.payment_methods.keys.map { |s| [ s.humanize, s ] } }
  filter :created_at
  filter :total_amount

  scope :all, default: true
  %w[pending pending_payment confirmed processing packed ready_to_ship shipped out_for_delivery delivered ndr_pending rto_initiated cancelled returned refunded].each do |s|
    scope s, -> { where(status: s) }
  end

  action_item :download_invoice, only: :show, if: -> { resource.invoice_number.present? } do
    link_to "Download Tax Invoice PDF", download_invoice_admin_order_path(resource)
  end

  action_item :approve, only: :show, if: -> { resource.status.in?(%w[pending pending_payment]) } do
    link_to "Confirm Order", approve_admin_order_path(resource), method: :post
  end

  action_item :mark_processing, only: :show, if: -> { resource.status == "confirmed" } do
    link_to "Mark Processing", mark_processing_admin_order_path(resource), method: :post
  end

  action_item :mark_packed, only: :show, if: -> { resource.status == "processing" } do
    link_to "Mark Packed", mark_packed_admin_order_path(resource), method: :post
  end

  action_item :create_shipment, only: :show, if: -> { resource.can_be_shipped? && resource.shiprocket_shipment.nil? } do
    link_to "Create Shiprocket Shipment", create_shipment_admin_order_path(resource), method: :post
  end

  action_item :sync_shipment, only: :show, if: -> { resource.shiprocket_shipment.present? } do
    link_to "Sync Shiprocket Status", sync_shipment_admin_order_path(resource), method: :post
  end

  action_item :mark_shipped, only: :show, if: -> { resource.status.in?(%w[processing packed ready_to_ship]) } do
    link_to "Mark Shipped", mark_shipped_admin_order_path(resource), method: :post
  end

  action_item :mark_delivered, only: :show, if: -> { resource.can_be_delivered? } do
    link_to "Mark Delivered", mark_delivered_admin_order_path(resource), method: :post
  end

  action_item :cancel_order, only: :show, if: -> { resource.can_be_cancelled? } do
    link_to "Cancel Order", cancel_order_admin_order_path(resource), method: :post, data: { confirm: "Cancel this order?" }
  end

  action_item :initiate_rto, only: :show, if: -> { resource.status.in?(%w[shipped in_transit out_for_delivery delivery_failed ndr_pending]) } do
    link_to "Initiate RTO", initiate_rto_admin_order_path(resource), method: :post, data: { confirm: "Mark order as RTO Initiated?" }
  end

  member_action :download_invoice, method: :get do
    if resource.invoice_number.blank?
      redirect_to resource_path, alert: "The tax invoice is issued when the order is marked shipped." and return
    end

    pdf = InvoicePdfService.generate_invoice_pdf(resource)
    send_data pdf, filename: "invoice-#{resource.order_number}.pdf", type: "application/pdf", disposition: "attachment"
  end

  member_action :approve, method: :post do
    resource.update_status!("confirmed", notes: "Order confirmed by seller", created_by: current_admin_user)
    AuditLog.record!(action: "order_confirmed", resource: resource, actor: current_admin_user)
    redirect_to resource_path, notice: "Order confirmed."
  end

  member_action :mark_processing, method: :post do
    resource.update_status!("processing", notes: "Order processing", created_by: current_admin_user)
    redirect_to resource_path, notice: "Order marked as processing."
  end

  member_action :mark_packed, method: :post do
    resource.update_status!("packed", notes: "Order packed and ready for dispatch", created_by: current_admin_user)
    redirect_to resource_path, notice: "Order marked as packed."
  end

  member_action :create_shipment, method: :post do
    CreateShiprocketShipmentJob.perform_later(resource.id)
    redirect_to resource_path, notice: "Shiprocket shipment creation queued."
  end

  member_action :create_shipment_now, method: :post do
    ShiprocketFulfillmentService.create_shipment!(
      order: resource,
      actor: current_admin_user,
      auto_assign_awb: true,
      check_serviceability_first: true
    )
    redirect_to resource_path, notice: "Shiprocket shipment created."
  rescue => e
    redirect_to resource_path, alert: "Shiprocket creation failed: #{e.message}"
  end

  member_action :create_shipment_only, method: :post do
    ShiprocketFulfillmentService.create_shipment!(
      order: resource,
      actor: current_admin_user,
      auto_assign_awb: false,
      check_serviceability_first: true
    )
    redirect_to admin_shiprocket_shipment_path(resource.reload.shiprocket_shipment, check_couriers: "1"),
                notice: "Shiprocket order created. Select a courier below to assign AWB."
  rescue => e
    redirect_to resource_path, alert: "Shiprocket creation failed: #{e.message}"
  end

  member_action :sync_shipment, method: :post do
    ShiprocketSyncShipmentStatusJob.perform_now(resource.shiprocket_shipment.id)
    redirect_to resource_path, notice: "Shiprocket status synchronized."
  rescue => e
    redirect_to resource_path, alert: "Tracking sync failed: #{e.message}"
  end

  member_action :mark_shipped, method: :post do
    resource.update_status!("shipped", notes: "Dispatched by seller", created_by: current_admin_user)
    redirect_to resource_path, notice: "Order marked as shipped."
  end

  action_item :verify_delivery_otp, only: :show, if: -> { resource.delivery_otp.present? && !resource.delivery_otp_verified? && resource.status.in?(%w[out_for_delivery delivery_failed ndr_pending]) } do
    link_to "Verify Delivery OTP", "#", onclick: "var c = prompt('Enter the OTP the customer gave the courier'); if (c) { var f = document.createElement('form'); f.method='post'; f.action='#{verify_delivery_otp_admin_order_path(resource)}'; var i = document.createElement('input'); i.name='code'; i.value=c; f.appendChild(i); var t = document.createElement('input'); t.name='authenticity_token'; t.value=document.querySelector('meta[name=csrf-token]').content; f.appendChild(t); document.body.appendChild(f); f.submit(); } return false;"
  end

  member_action :verify_delivery_otp, method: :post do
    if resource.verify_delivery_otp!(params[:code])
      resource.update_status!("delivered", notes: "Delivery confirmed with customer OTP", created_by: current_admin_user)
      redirect_to resource_path, notice: "OTP verified. Order marked as delivered."
    else
      redirect_to resource_path, alert: "Incorrect or locked OTP (#{Order::MAX_DELIVERY_OTP_ATTEMPTS} attempts allowed)."
    end
  end

  member_action :mark_delivered, method: :post do
    resource.update_status!("delivered", notes: "Marked delivered by seller", created_by: current_admin_user)
    redirect_to resource_path, notice: "Order marked as delivered."
  end

  member_action :cancel_order, method: :post do
    resource.update_status!("cancelled", notes: "Cancelled by seller", created_by: current_admin_user)
    AuditLog.record!(action: "order_cancelled", resource: resource, actor: current_admin_user)
    redirect_to resource_path, notice: "Order cancelled."
  end

  member_action :initiate_rto, method: :post do
    resource.update_status!("rto_initiated", notes: "RTO initiated by admin", created_by: current_admin_user)
    AuditLog.record!(action: "order_rto_initiated", resource: resource, actor: current_admin_user)
    redirect_to resource_path, notice: "Order marked as RTO Initiated."
  end

  member_action :issue_refund, method: :post do
    RefundService.issue_refund!(
      order: resource,
      amount: params[:amount].to_d,
      reason: params[:reason],
      admin: current_admin_user
    )
    redirect_to resource_path, notice: "Refund processed and credit note issued."
  rescue => e
    redirect_to resource_path, alert: e.message
  end

  member_action :add_admin_note, method: :post do
    resource.log_activity!(
      activity_type: "admin_note",
      description: params[:note],
      actor: current_admin_user,
      visible_to_customer: params[:visible_to_customer] == "1"
    )
    redirect_to resource_path, notice: "Note recorded."
  end
end
