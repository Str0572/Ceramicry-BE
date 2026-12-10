# Error tracking. Active only when SENTRY_DSN is set.
if ENV["SENTRY_DSN"].present?
  Sentry.init do |config|
    config.dsn = ENV["SENTRY_DSN"]
    config.environment = ENV.fetch("SENTRY_ENVIRONMENT", Rails.env)
    config.breadcrumbs_logger = [ :active_support_logger, :http_logger ]
    config.traces_sample_rate = ENV.fetch("SENTRY_TRACES_SAMPLE_RATE", "0.1").to_f
    config.send_default_pii = false
    config.excluded_exceptions += [ "ActionController::RoutingError", "ActiveRecord::RecordNotFound" ]
  end
end
