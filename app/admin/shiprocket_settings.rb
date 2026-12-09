ActiveAdmin.register_page "Shiprocket Settings" do
  menu parent: "Shipping & Serviceability", label: "Shiprocket Settings", priority: 4

  page_action :update_settings, method: :post do
    settings = BusinessSetting.current
    settings.update!(
      shiprocket_enabled: params[:shiprocket_enabled] == "1",
      shiprocket_pickup_location: params[:shiprocket_pickup_location].to_s.strip.presence,
      pincode: params[:pickup_pincode].to_s.strip,
      shiprocket_default_weight: params[:shiprocket_default_weight].to_d,
      shiprocket_default_length: params[:shiprocket_default_length].to_d,
      shiprocket_default_breadth: params[:shiprocket_default_breadth].to_d,
      shiprocket_default_height: params[:shiprocket_default_height].to_d
    )
    AuditLog.record!(
      action: "shiprocket_settings_updated",
      resource: settings,
      actor: current_admin_user,
      after_data: settings.saved_changes.except("updated_at")
    )
    redirect_to admin_shiprocket_settings_path, notice: "Shiprocket settings saved."
  rescue => e
    redirect_to admin_shiprocket_settings_path, alert: "Failed to save settings: #{e.message}"
  end

  page_action :test_connection, method: :post do
    result = ShiprocketService.new.test_connection!
    redirect_to admin_shiprocket_settings_path, notice: "Shiprocket connected (#{result[:mock_mode] ? 'Mock Mode' : 'Live API'}). Pickup location: #{result[:pickup_location]}."
  rescue => e
    redirect_to admin_shiprocket_settings_path, alert: "Connection test failed: #{e.message}"
  end

  page_action :sync_open_shipments, method: :post do
    ShiprocketSyncOpenShipmentsJob.perform_later
    redirect_to admin_shiprocket_settings_path, notice: "Open Shiprocket shipments sync queued."
  end

  content title: "Shiprocket Configuration & Health" do
    settings = BusinessSetting.current
    creds_ok = ShiprocketService.credentials_configured?
    webhook_secret_ok = ENV["SHIPROCKET_WEBHOOK_SECRET"].present?
    mock_on = ENV["SHIPROCKET_MOCK"] == "true" && !Rails.env.production?

    columns do
      column do
        panel "Connection & Credentials Status" do
          para "API Credentials (SHIPROCKET_EMAIL / SHIPROCKET_PASSWORD): #{creds_ok ? 'Configured' : 'Missing'}"
          para "Mode: #{mock_on ? 'Sandbox Mock (non-production)' : 'Live Shiprocket API'}"
          para "Webhook Secret (SHIPROCKET_WEBHOOK_SECRET): #{webhook_secret_ok ? 'Configured' : 'Not Configured'}"
          para "Integration Enabled: #{settings.shiprocket_enabled? ? 'Yes' : 'No'}"
          para "Last Successful Sync: #{settings.shiprocket_last_synced_at || 'Never'}"
          para("Last Error: #{settings.shiprocket_last_error.presence || 'None'}")

          div style: "display: flex; gap: 10px; margin-top: 12px;" do
            span link_to("Test Shiprocket Connection", admin_shiprocket_settings_test_connection_path, method: :post, class: "button")
            span link_to("Sync All Open Shipments", admin_shiprocket_settings_sync_open_shipments_path, method: :post, class: "button")
          end
        end

        panel "Webhook Configuration Instructions" do
          para "Endpoint URL: #{ENV.fetch('BACKEND_BASE_URL', 'https://your-backend-domain')}/api/shiprocket/webhook"
          para "Header: X-Api-Key or X-Shiprocket-Token matching ENV['SHIPROCKET_WEBHOOK_SECRET']"
          para "Credentials and webhook secrets are read strictly from environment / Rails encrypted credentials and never stored in plain text in the database."
        end
      end

      column do
        panel "Pickup & Default Package Settings" do
          render locals: { settings: settings }, inline: <<-ERB
            <%= form_with url: admin_shiprocket_settings_update_settings_path, method: :post do |f| %>
              <div style="display: flex; flex-direction: column; gap: 10px; max-width: 480px;">
                <label>
                  <%= check_box_tag :shiprocket_enabled, "1", settings.shiprocket_enabled? %>
                  <strong>Enable Shiprocket Integration</strong>
                </label>
                <div>
                  <label><strong>Shiprocket Pickup Location Name</strong></label><br/>
                  <%= text_field_tag :shiprocket_pickup_location, settings.effective_pickup_location, style: "width: 100%;" %>
                </div>
                <div>
                  <label><strong>Origin Pickup Pincode (6-digit)</strong></label><br/>
                  <%= text_field_tag :pickup_pincode, settings.pincode, style: "width: 100%;" %>
                </div>
                <div style="display: grid; grid-template-columns: 1fr 1fr; gap: 10px;">
                  <div>
                    <label>Default Weight (kg)</label><br/>
                    <%= number_field_tag :shiprocket_default_weight, settings.shiprocket_default_weight, step: "0.01", min: "0.1" %>
                  </div>
                  <div>
                    <label>Default Length (cm)</label><br/>
                    <%= number_field_tag :shiprocket_default_length, settings.shiprocket_default_length, step: "0.1", min: "1" %>
                  </div>
                  <div>
                    <label>Default Breadth (cm)</label><br/>
                    <%= number_field_tag :shiprocket_default_breadth, settings.shiprocket_default_breadth, step: "0.1", min: "1" %>
                  </div>
                  <div>
                    <label>Default Height (cm)</label><br/>
                    <%= number_field_tag :shiprocket_default_height, settings.shiprocket_default_height, step: "0.1", min: "1" %>
                  </div>
                </div>
                <div>
                  <%= f.submit "Save Shiprocket Settings" %>
                </div>
              </div>
            <% end %>
          ERB
        end
      end
    end
  end
end

ActiveAdmin.register ShiprocketIntegrationLog do
  menu parent: "Shipping & Serviceability", label: "Integration Logs", priority: 5
  actions :index, :show

  includes :order, :shiprocket_shipment

  scope :all, default: true
  scope("Failures") { |s| s.where(success: false) }

  filter :operation
  filter :success
  filter :http_status
  filter :created_at

  index do
    id_column
    column("Order") { |l| l.order ? link_to(l.order.order_number, admin_order_path(l.order)) : "-" }
    column :operation
    column :http_method
    column :endpoint
    column :http_status
    column :success do |l|
      status_tag(l.success ? "ok" : "error")
    end
    column :duration_ms
    column :error_message
    column :created_at
    actions
  end
end
