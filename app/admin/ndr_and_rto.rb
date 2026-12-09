ActiveAdmin.register NdrRecord do
  menu parent: "Shipping & Serviceability", label: "NDR Management", priority: 2
  actions :index, :show

  includes :order, :shiprocket_shipment, :submitted_by

  scope :all, default: true
  scope("Open") { |s| s.where(status: "open") }
  scope("Reattempt Scheduled") { |s| s.where(status: "reattempt_scheduled") }
  scope("RTO Initiated") { |s| s.where(status: "rto_initiated") }
  scope("Resolved") { |s| s.where(status: "resolved") }
  scope("Failed") { |s| s.where(action_status: "failed") }

  filter :awb_code
  filter :courier_name
  filter :status, as: :select, collection: -> { NdrRecord::STATUSES }
  filter :reported_at

  index do
    id_column
    column("Order") { |n| link_to n.order.order_number, admin_order_path(n.order) }
    column("AWB") { |n| link_to(n.awb_code, admin_shiprocket_shipment_path(n.shiprocket_shipment)) }
    column :courier_name
    column("Customer") { |n| "#{n.order.shipping_address&.name} (#{n.order.shipping_address&.phone})" }
    column :attempt_number
    column :ndr_reason
    column :status do |n|
      status_tag n.status
    end
    column :action_taken
    column :action_status
    column :reported_at
    actions
  end

  show do
    order = resource.order
    attributes_table do
      row("Order") { link_to order.order_number, admin_order_path(order) }
      row("Shipment") { link_to resource.shiprocket_shipment.sr_shipment_id, admin_shiprocket_shipment_path(resource.shiprocket_shipment) }
      row :awb_code
      row :courier_name
      row("Customer Name") { order.shipping_address&.name }
      row("Customer Phone") { order.shipping_address&.phone }
      row("Shipping Address") { order.shipping_address_full }
      row :attempt_number
      row :ndr_reason
      row :status do
        status_tag resource.status
      end
      row :action_taken
      row :action_status
      row :action_payload
      row :courier_response
      row :submitted_by
      row :action_submitted_at
      row :reported_at
    end

    if resource.status.in?(%w[open failed]) || resource.action_status == "failed"
      panel "Submit Shiprocket NDR Action" do
        render inline: <<~'ERB'
          <%= form_with url: submit_action_admin_ndr_record_path(resource), method: :post do |f| %>
            <div style="display: flex; flex-direction: column; gap: 10px; max-width: 560px;">
              <div>
                <label><strong>Action</strong></label><br/>
                <%= select_tag :ndr_action, options_for_select([['Request Re-attempt', 're-attempt'], ['Return to Origin (RTO)', 'return']]) %>
              </div>
              <div>
                <label><strong>Deferred / Re-attempt Date (optional)</strong></label><br/>
                <%= date_field_tag :deferred_date %>
              </div>
              <div>
                <label><strong>Updated Phone (optional)</strong></label><br/>
                <%= text_field_tag :phone, resource.order.shipping_address&.phone, style: "width: 100%;" %>
              </div>
              <div>
                <label><strong>Updated Address Line 1 (optional)</strong></label><br/>
                <%= text_field_tag :address, resource.order.shipping_address&.address_line1, style: "width: 100%;" %>
              </div>
              <div>
                <label><strong>Comments / Instructions</strong></label><br/>
                <%= text_area_tag :comments, nil, rows: 3, style: "width: 100%;", placeholder: "Instructions for courier reattempt..." %>
              </div>
              <div>
                <%= f.submit "Submit Action to Shiprocket", data: { confirm: "Submit this NDR action to Shiprocket?" } %>
              </div>
            </div>
          <% end %>
        ERB
      end
    end
  end

  member_action :submit_action, method: :post do
    ShiprocketFulfillmentService.submit_ndr_action!(
      ndr_record: resource,
      action: params[:ndr_action],
      comments: params[:comments],
      deferred_date: params[:deferred_date].presence,
      address: params[:address].presence,
      phone: params[:phone].presence,
      actor: current_admin_user
    )
    redirect_to resource_path, notice: "NDR action '#{params[:ndr_action]}' submitted to Shiprocket."
  rescue => e
    redirect_to resource_path, alert: "NDR action failed: #{e.message}"
  end
end

ActiveAdmin.register RtoInspection do
  menu parent: "Shipping & Serviceability", label: "RTO Management", priority: 3
  actions :index, :show

  includes :order, :shiprocket_shipment, :admin_user

  scope :all, default: true
  scope("Pending Physical Verification") { |s| s.where(status: "pending_verification") }
  scope("Verified") { |s| s.where(status: "verified") }

  filter :order_order_number, as: :string, label: "Order Number"
  filter :status, as: :select, collection: -> { RtoInspection::STATUSES }
  filter :created_at

  index do
    id_column
    column("Order") { |r| link_to r.order.order_number, admin_order_path(r.order) }
    column("AWB") { |r| r.shiprocket_shipment&.awb_code || "-" }
    column("Courier") { |r| r.shiprocket_shipment&.courier_name || "-" }
    column("Order Status") { |r| status_tag r.order.status }
    column :rto_reason
    column :status do |r|
      status_tag r.status
    end
    column :verified_at
    column :created_at
    actions
  end

  show do
    order = resource.order
    attributes_table do
      row("Order") { link_to order.order_number, admin_order_path(order) }
      row("Order Status") { status_tag order.status }
      row("Shiprocket Shipment") do
        link_to(resource.shiprocket_shipment.awb_code || resource.shiprocket_shipment.sr_shipment_id, admin_shiprocket_shipment_path(resource.shiprocket_shipment)) if resource.shiprocket_shipment
      end
      row :rto_reason
      row :status do
        status_tag resource.status
      end
      row :admin_user
      row :verified_at
      row :notes
      row :item_results
    end

    if resource.status == "pending_verification"
      panel "Physical Return Verification (Inventory updates ONLY after verification)" do
        render inline: <<~'ERB'
          <%= form_with url: verify_admin_rto_inspection_path(resource), method: :post do |f| %>
            <% resource.order.order_items.includes(:product, :variant).each do |oi| %>
              <div style="margin: 8px 0; padding: 8px; background: #f9fafb; border-radius: 6px;">
                <strong><%= oi.product_name_with_variant %></strong> (Ordered Qty: <%= oi.active_quantity %>)
                <div style="display: flex; gap: 10px; margin-top: 6px; flex-wrap: wrap;">
                  <%= number_field_tag "quantities[#{oi.id}]", oi.active_quantity, min: 0, max: oi.active_quantity %>
                  <%= select_tag "dispositions[#{oi.id}]", options_for_select([['Restock (Sellable)', 'restock'], ['Damaged (Write-off)', 'damaged'], ['Missing', 'missing'], ['Incomplete', 'incomplete']]) %>
                  <%= text_field_tag "item_notes[#{oi.id}]", nil, placeholder: "Item condition note" %>
                </div>
              </div>
            <% end %>
            <div style="margin-top: 10px;">
              <%= text_area_tag :notes, nil, rows: 3, style: "width: 100%; max-width: 560px;", placeholder: "Overall RTO physical inspection notes..." %>
            </div>
            <div style="margin-top: 10px;">
              <%= f.submit "Confirm Physical Verification & Update Inventory", data: { confirm: "Verify RTO physical inspection? Only items marked Restock will be added back to inventory." } %>
            </div>
          <% end %>
        ERB
      end
    end
  end

  member_action :verify, method: :post do
    dispositions = (params[:dispositions] || {}).map do |oi_id, disp|
      {
        order_item_id: oi_id.to_i,
        quantity: params.dig(:quantities, oi_id).to_i,
        disposition: disp,
        notes: params.dig(:item_notes, oi_id)
      }
    end
    ShiprocketFulfillmentService.verify_rto_inspection!(
      rto_inspection: resource,
      item_dispositions: dispositions,
      notes: params[:notes],
      admin: current_admin_user
    )
    redirect_to resource_path, notice: "RTO physical inspection verified."
  rescue => e
    redirect_to resource_path, alert: "Verification failed: #{e.message}"
  end
end
