# Loud warnings at boot for production settings that silently break payments, shipping or CORS.
# Nothing here changes behaviour; it only logs so the problem is visible in the Render logs.
Rails.application.config.after_initialize do
  next unless Rails.env.production?

  warn_config = lambda do |message|
    Rails.logger.error("[CONFIG WARNING] #{message}")
    warn("[CONFIG WARNING] #{message}")
  end

  cf_env = ENV.fetch("CASHFREE_ENV", "sandbox").to_s.downcase
  cf_id = ENV["CASHFREE_APP_ID"].to_s
  if cf_env == "production" && cf_id.start_with?("TEST")
    warn_config.call("CASHFREE_ENV is production but CASHFREE_APP_ID is a sandbox (TEST) key; live payments will fail.")
  end
  if cf_env != "production" && cf_id.present? && !cf_id.start_with?("TEST")
    warn_config.call("CASHFREE_ENV is #{cf_env} but CASHFREE_APP_ID looks like a live key.")
  end

  warn_config.call("SHIPROCKET_WEBHOOK_SECRET is not set; Shiprocket tracking webhooks will be rejected.") if ENV["SHIPROCKET_WEBHOOK_SECRET"].blank?
  warn_config.call("FRONTEND_URL is not set; the storefront will be blocked by CORS and WebSockets.") if ENV["FRONTEND_URL"].blank?
  warn_config.call("SENTRY_DSN is not set; errors will not be reported.") if ENV["SENTRY_DSN"].blank?
  warn_config.call("BACKUP_S3_BUCKET is not set; database backups are not copied off the server.") if ENV["BACKUP_S3_BUCKET"].blank?
end
