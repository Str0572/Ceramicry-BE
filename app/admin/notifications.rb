ActiveAdmin.register NotificationTemplate do
  menu parent: "Support & Notifications", priority: 2
  permit_params :event_type, :title_template, :body_template, :in_app_enabled, :email_enabled, :push_enabled, :is_promotional

  index do
    selectable_column
    column :event_type
    column :title_template
    column :in_app_enabled
    column :email_enabled
    column :push_enabled
    column :is_promotional
    actions
  end
end

ActiveAdmin.register NotificationDeliveryLog do
  menu parent: "Support & Notifications", priority: 3
  actions :index, :show

  includes :account

  scope :all, default: true
  scope("Failed") { |s| s.where(status: "failed") }
  scope("Sent") { |s| s.where(status: "sent") }

  index do
    id_column
    column :channel
    column :event_type
    column :recipient
    column :status do |l|
      status_tag l.status
    end
    column :attempts
    column :error_message
    column :sent_at
    column :created_at
  end

  filter :channel, as: :select, collection: -> { NotificationDeliveryLog::CHANNELS }
  filter :status, as: :select, collection: -> { NotificationDeliveryLog::STATUSES }
  filter :event_type
  filter :created_at
end

ActiveAdmin.register_page "Broadcast Announcements" do
  menu parent: "Support & Notifications", priority: 4

  page_action :send_broadcast, method: :post do
    promotional = params[:promotional] == "1"
    ids = params[:account_ids].present? ? params[:account_ids].split(",").map(&:to_i).reject(&:zero?) : nil
    count = NotificationService.broadcast_announcement(
      title: params[:title],
      message: params[:message],
      promotional: promotional,
      account_ids: ids,
      action_url: params[:action_url].presence || "/product"
    )
    AuditLog.record!(action: "notification_broadcast", resource: Notification, actor: current_admin_user, after_data: { title: params[:title], sent_count: count })
    redirect_to admin_broadcast_announcements_path, notice: "Broadcast queued/delivered to #{count} eligible customers."
  end

  content title: "Send Announcement / Promotional Notification" do
    panel "Compose Broadcast" do
      render inline: <<-ERB
        <%= form_with url: admin_broadcast_announcements_send_broadcast_path, method: :post do |f| %>
          <div style="display: flex; flex-direction: column; gap: 12px; max-width: 640px;">
            <div>
              <label><strong>Title</strong></label><br/>
              <%= text_field_tag :title, nil, required: true, style: "width: 100%;" %>
            </div>
            <div>
              <label><strong>Message</strong></label><br/>
              <%= text_area_tag :message, nil, rows: 4, required: true, style: "width: 100%;" %>
            </div>
            <div>
              <label><strong>Action URL</strong> (e.g. /product)</label><br/>
              <%= text_field_tag :action_url, "/product", style: "width: 100%;" %>
            </div>
            <div>
              <label><strong>Target Account IDs</strong> (optional comma-separated, leave blank for all eligible)</label><br/>
              <%= text_field_tag :account_ids, nil, placeholder: "e.g. 1,2,5", style: "width: 100%;" %>
            </div>
            <div>
              <label><%= check_box_tag :promotional, "1", true %> Promotional message (respects customer promotional opt-in consent)</label>
            </div>
            <div>
              <%= f.submit "Send Notification Broadcast", data: { confirm: "Send this notification to eligible customers?" } %>
            </div>
          </div>
        <% end %>
      ERB
    end
  end
end
