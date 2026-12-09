ActiveAdmin.register SupportTicket do
  menu parent: "Support & Notifications", priority: 1
  permit_params :status, :priority, :assigned_admin_id

  includes :account, :order, :assigned_admin

  index do
    selectable_column
    column :ticket_number do |t|
      link_to t.ticket_number, admin_support_ticket_path(t)
    end
    column("Customer") { |t| t.account ? link_to(t.account.full_name, admin_account_path(t.account)) : "-" }
    column("Order") { |t| t.order ? link_to(t.order.order_number, admin_order_path(t.order)) : "-" }
    column :category
    column :subject
    column :priority do |t|
      status_tag t.priority
    end
    column :status do |t|
      status_tag t.status
    end
    column("Assigned To") { |t| t.assigned_admin&.email || "Unassigned" }
    column("Resp (min)", &:response_time_minutes)
    column("Res (min)", &:resolution_time_minutes)
    column :created_at
    actions
  end

  filter :ticket_number
  filter :category, as: :select, collection: -> { SupportTicket::CATEGORIES }
  filter :status, as: :select, collection: -> { SupportTicket::STATUSES }
  filter :priority, as: :select, collection: -> { SupportTicket::PRIORITIES }
  filter :assigned_admin, as: :select, collection: -> { AdminUser.pluck(:email, :id) }
  filter :created_at

  controller do
    def find_resource
      id = params[:id].to_s
      scoped_collection.find_by(ticket_number: id) || scoped_collection.find(id)
    end
  end

  show do
    attributes_table do
      row :ticket_number
      row :account do |t|
        t.account ? link_to(t.account.full_name, admin_account_path(t.account)) : "-"
      end
      row :order do |t|
        t.order ? link_to(t.order.order_number, admin_order_path(t.order)) : "-"
      end
      row :category
      row :priority
      row :status
      row :assigned_admin
      row :subject
      row :description
      row :first_responded_at
      row("Response Time (mins)", &:response_time_minutes)
      row :resolved_at
      row("Resolution Time (mins)", &:resolution_time_minutes)
      row :reopened_count
      row :attachments do |t|
        if t.attachments.attached?
          t.attachments.map { |f| link_to(f.filename.to_s, url_for(f), target: "_blank", rel: "noopener") }.join("<br/>").html_safe
        end
      end
    end

    panel "Reply / Internal Note" do
      render inline: <<-ERB
        <%= form_with url: add_reply_admin_support_ticket_path(resource), method: :post do |f| %>
          <div style="display: flex; flex-direction: column; gap: 10px;">
            <%= text_area_tag :body, nil, rows: 3, placeholder: "Write reply to customer or internal note...", required: true, style: "width: 100%;" %>
            <div style="display: flex; gap: 12px; align-items: center;">
              <label><%= check_box_tag :internal_note, "1", false %> Internal Admin Note (hidden from customer)</label>
              <%= select_tag :new_status, options_for_select(SupportTicket::STATUSES.map { |s| [s.humanize, s] }, resource.status), include_blank: "Keep current status" %>
              <%= f.submit "Send Message" %>
            </div>
          </div>
        <% end %>
      ERB
    end

    panel "Conversation & Internal Notes History" do
      table_for resource.messages.includes(:sender).order(created_at: :asc) do
        column("Visibility") { |m| m.internal_note? ? status_tag("Internal Note", class: "cancelled") : status_tag("Customer Visible", class: "confirmed") }
        column("Sender", &:sender_name)
        column :body
        column :created_at
      end
    end
  end

  form do |f|
    f.inputs "Ticket Management" do
      f.input :status, as: :select, collection: SupportTicket::STATUSES
      f.input :priority, as: :select, collection: SupportTicket::PRIORITIES
      f.input :assigned_admin_id, as: :select, collection: AdminUser.pluck(:email, :id), include_blank: "Unassigned"
    end
    f.actions
  end

  member_action :add_reply, method: :post do
    resource.messages.create!(
      sender: current_admin_user,
      body: params[:body],
      internal_note: params[:internal_note] == "1"
    )
    if params[:new_status].present? && params[:new_status] != resource.status
      resource.transition_status!(params[:new_status], admin: current_admin_user)
    end
    redirect_to resource_path, notice: "Message added."
  rescue => e
    redirect_to resource_path, alert: e.message
  end
end
