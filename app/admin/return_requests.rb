ActiveAdmin.register ReturnRequest do
  menu parent: "Orders & Fulfillment", priority: 2
  actions :index, :show

  includes :order, :account, :reviewed_by

  controller do
    def find_resource
      id = params[:id].to_s
      scoped_collection.find_by(return_number: id) || scoped_collection.find(id)
    end
  end

  index do
    selectable_column
    column :return_number do |r|
      link_to r.return_number, admin_return_request_path(r)
    end
    column("Order") { |r| link_to r.order.order_number, admin_order_path(r.order) }
    column("Customer") { |r| r.account&.full_name }
    column :reason
    column :status do |r|
      status_tag r.status
    end
    column :inspection_status
    column :refund_amount do |r|
      "₹#{r.refund_amount}"
    end
    column :created_at
    actions
  end

  filter :return_number
  filter :status, as: :select, collection: -> { ReturnRequest::STATUSES }
  filter :inspection_status, as: :select, collection: -> { ReturnRequest::INSPECTION_STATUSES }
  filter :created_at

  show do
    attributes_table do
      row :return_number
      row("Order") { |r| link_to r.order.order_number, admin_order_path(r.order) }
      row("Customer") { |r| r.account&.full_name }
      row :reason
      row :comments
      row :status
      row :inspection_status
      row :inspection_notes
      row :refund_amount
      row :approved_at
      row :received_at
      row :inspected_at
      row :refunded_at
      row :images do |r|
        if r.images.attached?
          r.images.map { |img| image_tag url_for(img), size: "120x120" }.join(" ").html_safe
        end
      end
    end

    panel "Returned Items & Inspection" do
      table_for resource.return_items.includes(:order_item) do
        column("Item") { |ri| ri.order_item&.product_name_with_variant }
        column :quantity
        column :condition
        column :disposition
        column :refund_amount
      end

      if resource.status == "received"
        render inline: <<~'ERB'
          <div style="margin-top: 14px; padding: 12px; background: #f9fafb; border-radius: 6px;">
            <strong>Inspect Returned Items &amp; Classify Inventory</strong>
            <%= form_with url: inspect_items_admin_return_request_path(resource), method: :post do |f| %>
              <% resource.return_items.each do |ri| %>
                <div style="margin: 8px 0;">
                  <span><%= ri.order_item&.product_name %> (Qty: <%= ri.quantity %>)</span>
                  <%= select_tag "dispositions[#{ri.id}]", options_for_select([['Restock (Sellable)', 'restock'], ['Damaged (Write-off)', 'damaged'], ['Rejected', 'rejected']]) %>
                </div>
              <% end %>
              <div style="margin-top: 8px;">
                <%= text_field_tag :inspection_notes, nil, placeholder: "Inspection notes", style: "min-width: 300px;" %>
                <label style="margin-left: 10px;"><%= check_box_tag :issue_refund, "1", true %> Issue Refund &amp; Credit Note</label>
              </div>
              <div style="margin-top: 10px;"><%= f.submit "Complete Inspection" %></div>
            <% end %>
          </div>
        ERB
      end
    end
  end

  action_item :approve, only: :show, if: -> { resource.status == "requested" } do
    link_to "Approve Return", approve_admin_return_request_path(resource), method: :post
  end

  action_item :reject, only: :show, if: -> { resource.status == "requested" } do
    link_to "Reject Return", reject_admin_return_request_path(resource), method: :post
  end

  action_item :mark_received, only: :show, if: -> { resource.status.in?(%w[approved pickup_scheduled]) } do
    link_to "Mark Package Received", mark_received_admin_return_request_path(resource), method: :post
  end

  action_item :book_pickup, only: :show, if: -> { resource.status == "approved" && resource.return_awb_code.blank? } do
    link_to "Book Return Pickup", book_pickup_admin_return_request_path(resource), method: :post
  end

  member_action :book_pickup, method: :post do
    ReturnPickupService.book!(return_request: resource, admin: current_admin_user)
    redirect_to resource_path, notice: "Return pickup booked (AWB #{resource.reload.return_awb_code})."
  rescue ReturnPickupService::PickupError => e
    redirect_to resource_path, alert: "Pickup booking failed: #{e.message}"
  end

  member_action :approve, method: :post do
    ReturnProcessingService.approve!(return_request: resource, admin: current_admin_user)
    redirect_to resource_path, notice: "Return approved."
  end

  member_action :reject, method: :post do
    ReturnProcessingService.reject!(return_request: resource, admin: current_admin_user, reason: params[:reason].presence || "Rejected by quality team")
    redirect_to resource_path, notice: "Return rejected."
  end

  member_action :mark_received, method: :post do
    ReturnProcessingService.mark_received!(return_request: resource, admin: current_admin_user)
    redirect_to resource_path, notice: "Return marked as received. Please inspect items before restocking."
  end

  member_action :inspect_items, method: :post do
    disps = (params[:dispositions] || {}).map do |ri_id, disp|
      { return_item_id: ri_id.to_i, disposition: disp }
    end
    ReturnProcessingService.inspect_and_process!(
      return_request: resource,
      admin: current_admin_user,
      item_dispositions: disps,
      inspection_notes: params[:inspection_notes],
      issue_refund: params[:issue_refund] == "1"
    )
    redirect_to resource_path, notice: "Inspection completed and inventory/refunds updated."
  rescue => e
    redirect_to resource_path, alert: e.message
  end
end
