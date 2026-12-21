ActiveAdmin.register BusinessSetting do
  menu parent: "Security & Compliance", priority: 1
  actions :index, :show, :edit, :update
  config.filters = false

  permit_params :business_name, :legal_name, :address, :state, :pincode, :gstin, :pan, :cin,
                :support_email, :support_phone, :grievance_officer_name, :grievance_officer_email,
                :grievance_officer_phone, :invoice_prefix, :credit_note_prefix,
                :free_shipping_threshold, :default_shipping_fee, :default_processing_days,
                :dispatch_cutoff_hour, :abandoned_cart_hours, :ga4_measurement_id, :gtm_container_id, :meta_pixel_id,
                :google_ads_id, :email_enabled, :push_enabled

  index do
    column :business_name
    column :legal_name
    column :state
    column :gstin
    column :invoice_prefix
    column :free_shipping_threshold
    column :default_shipping_fee
    actions
  end

  form do |f|
    f.semantic_errors
    f.inputs "Business & GST" do
      f.input :business_name
      f.input :legal_name
      f.input :address, as: :text, input_html: { rows: 3 }
      f.input :state, as: :select, collection: GstStateCodes.state_names, hint: "Seller state decides CGST+SGST vs IGST"
      f.input :pincode
      f.input :gstin, hint: "15-character GSTIN; checksum is validated"
      f.input :pan
      f.input :cin
      f.input :invoice_prefix, hint: "Max 5 characters so invoice numbers stay within 16 characters (Rule 46)"
      f.input :credit_note_prefix, hint: "Max 5 characters"
    end
    f.inputs "Support & grievance officer" do
      f.input :support_email
      f.input :support_phone
      f.input :grievance_officer_name
      f.input :grievance_officer_email
      f.input :grievance_officer_phone
    end
    f.inputs "Shipping & operations" do
      f.input :free_shipping_threshold, min: 0, step: 0.01
      f.input :default_shipping_fee, min: 0, step: 0.01, hint: "Charged inclusive of GST"
      f.input :default_processing_days
      f.input :dispatch_cutoff_hour
      f.input :abandoned_cart_hours
    end
    f.inputs "Marketing & notifications" do
      f.input :ga4_measurement_id, hint: "Format G-XXXXXXXXXX. Leave empty if Google Tag Manager already sends your Analytics data."
      f.input :gtm_container_id, label: "Google Tag Manager container ID", hint: "Format GTM-XXXXXXX. When set, the shop sends its shopping events to Tag Manager instead of loading Google Analytics separately."
      f.input :meta_pixel_id
      f.input :google_ads_id
      f.input :email_enabled
      f.input :push_enabled
    end
    f.actions
  end

  after_save do |setting|
    AuditLog.record!(action: "business_settings_updated", resource: setting, actor: current_admin_user, after_data: setting.saved_changes.except("updated_at"))
  end
end

ActiveAdmin.register LegalPage do
  menu parent: "Security & Compliance", priority: 2
  permit_params :slug, :title, :content, :active, :version, :published_at

  controller do
    def find_resource
      id = params[:id].to_s
      scoped_collection.find_by(slug: id) || scoped_collection.find(id)
    end
  end

  index do
    column :slug
    column :title
    column :version
    column :active
    column :published_at
    actions
  end
end

ActiveAdmin.register AuditLog do
  menu parent: "Security & Compliance", priority: 3
  actions :index, :show

  index do
    id_column
    column :actor_label
    column :action
    column :resource_type
    column :resource_id
    column :ip_address
    column :created_at
    actions
  end

  filter :action
  filter :resource_type
  filter :actor_label
  filter :created_at
end

ActiveAdmin.register WebhookEvent do
  menu parent: "Security & Compliance", priority: 4
  actions :index, :show

  scope :all, default: true
  scope("Shiprocket") { |s| s.where(provider: "shiprocket") }
  scope("Failed") { |s| s.where(status: "failed") }

  index do
    id_column
    column :provider
    column :event_type
    column :status do |w|
      status_tag w.status
    end
    column :error_message
    column :processed_at
    column :created_at
    column("Actions") do |w|
      if w.provider == "shiprocket" && w.status == "failed"
        link_to "Retry", retry_webhook_admin_webhook_event_path(w), method: :post
      else
        link_to "View", admin_webhook_event_path(w)
      end
    end
  end

  member_action :retry_webhook, method: :post do
    if resource.provider == "shiprocket"
      ProcessShiprocketWebhookJob.perform_now(resource.id)
      redirect_to admin_webhook_events_path, notice: "Shiprocket webhook reprocessed."
    else
      redirect_to admin_webhook_events_path, alert: "Retry only supported for Shiprocket webhooks here."
    end
  rescue => e
    redirect_to admin_webhook_events_path, alert: "Retry failed: #{e.message}"
  end
end

ActiveAdmin.register AdminLoginHistory do
  menu parent: "Security & Compliance", priority: 5
  actions :index, :show

  includes :admin_user

  index do
    id_column
    column :email
    column :ip_address
    column :status do |h|
      status_tag h.status
    end
    column :suspicious
    column :failure_reason
    column :logged_in_at
    actions
  end
end

ActiveAdmin.register_page "System Health & Monitoring" do
  menu parent: "Security & Compliance", priority: 6

  page_action :run_backup, method: :post do
    DatabaseBackupJob.perform_later
    redirect_to admin_system_health_monitoring_path, notice: "Database backup job queued."
  end

  content title: "System Health, Background Jobs & Integrations" do
    db_ok = ActiveRecord::Base.connection.active? rescue false
    failed_jobs = SolidQueue::FailedExecution.includes(:job).order(created_at: :desc).limit(20) rescue []
    failed_webhooks = WebhookEvent.where(status: "failed").recent.limit(15)
    failed_notifications = NotificationDeliveryLog.where(status: "failed").order(created_at: :desc).limit(15)

    panel "Environment & Service Status" do
      para "Database: #{db_ok ? 'CONNECTED' : 'ERROR'}"
      para "Cashfree Gateway: #{ENV['CASHFREE_APP_ID'].present? && ENV['CASHFREE_SECRET_KEY'].present? ? 'Configured' : 'Missing Credentials'}"
      para "Shiprocket API: #{ENV['SHIPROCKET_EMAIL'].present? && ENV['SHIPROCKET_PASSWORD'].present? ? 'Configured' : (ENV['SHIPROCKET_MOCK'] == 'true' ? 'Sandbox Mock Mode' : 'Missing Credentials')}"
      para "Email Mailer: #{ENV['SMTP_API_KEY'].present? ? 'Configured (Brevo API)' : (ENV['SMTP_USERNAME'].present? ? 'Configured (SMTP)' : 'Not Configured')}"
      para "Backup Schedule: Daily at 2:00 AM (Retention: #{ENV.fetch('DB_BACKUP_RETENTION_DAYS', 14)} days)"
      div do
        link_to "Queue Manual Database Backup", admin_system_health_monitoring_run_backup_path, method: :post, class: "button"
      end
    end

    panel "Failed Background Jobs (#{failed_jobs.size})" do
      if failed_jobs.any?
        table_for failed_jobs do
          column("Job") { |fj| fj.job&.class_name }
          column :error
          column :created_at
        end
      else
        para "No failed background jobs."
      end
    end

    panel "Failed Webhooks (#{failed_webhooks.size})" do
      if failed_webhooks.any?
        table_for failed_webhooks do
          column :provider
          column :event_type
          column :error_message
          column :created_at
        end
      else
        para "No failed webhook deliveries."
      end
    end

    panel "Failed Notification Deliveries (#{failed_notifications.size})" do
      if failed_notifications.any?
        table_for failed_notifications do
          column :channel
          column :event_type
          column :error_message
          column :created_at
        end
      else
        para "No failed notification deliveries."
      end
    end
  end
end
