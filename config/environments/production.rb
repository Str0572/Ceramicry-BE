require "active_support/core_ext/integer/time"

Rails.application.configure do
  # Settings specified here will take precedence over those in config/application.rb.
  # BACKEND_BASE_URL may be a full URL with a trailing slash; only host/protocol are used for links.
  backend_uri = URI.parse(ENV.fetch("BACKEND_BASE_URL", "https://ceramicry.onrender.com").to_s.strip)
  backend_url_options = { host: backend_uri.host, protocol: backend_uri.scheme || "https" }
  backend_url_options[:port] = backend_uri.port if backend_uri.port && ![ 80, 443 ].include?(backend_uri.port)
  Rails.application.routes.default_url_options.merge!(backend_url_options)
  config.active_storage.default_url_options = backend_url_options

  frontend_origins = ENV.fetch("FRONTEND_URL", "").split(",").map { |u| u.strip.chomp("/") }.reject(&:empty?)

  # WebSockets are only accepted from the storefront.
  config.action_cable.allowed_request_origins = frontend_origins
  config.action_cable.url = ENV["ACTION_CABLE_URL"] if ENV["ACTION_CABLE_URL"].present?

  # Code is not reloaded between requests.
  config.enable_reloading = false

  # Eager load code on boot for better performance and memory savings (ignored by Rake tasks).
  config.eager_load = true

  # Full error reports are disabled.
  config.consider_all_requests_local = false

  # Cache assets for far-future expiry since they are all digest stamped.
  config.public_file_server.headers = { "cache-control" => "public, max-age=#{1.year.to_i}" }

  # Enable serving of images, stylesheets, and JavaScripts from an asset server.
  # config.asset_host = "http://assets.example.com"

  # Store uploaded files on the local file system (see config/storage.yml for options).
  config.active_storage.service = :cloudinary

  # Assume all access to the app is happening through a SSL-terminating reverse proxy.
  config.assume_ssl = true

  # Force all access to the app over SSL, use Strict-Transport-Security, and use secure cookies.
  config.force_ssl = true

  # Skip http-to-https redirect for the default health check endpoint.
  # config.ssl_options = { redirect: { exclude: ->(request) { request.path == "/up" } } }

  # Log to STDOUT with the current request id as a default log tag.
  config.log_tags = [ :request_id ]
  config.logger   = ActiveSupport::TaggedLogging.logger(STDOUT)

  # Change to "debug" to log everything (including potentially personally-identifiable information!)
  config.log_level = ENV.fetch("RAILS_LOG_LEVEL", "info")

  # Prevent health checks from clogging up the logs.
  config.silence_healthcheck_path = "/up"

  # Don't log any deprecations.
  config.active_support.report_deprecations = false

  config.cache_store = :solid_cache_store
  config.active_job.queue_adapter = :solid_queue

  # Ignore bad email addresses and do not raise email delivery errors.
  # Set this to true and configure the email server for immediate delivery to raise delivery errors.
  config.action_mailer.raise_delivery_errors = true

  config.action_mailer.perform_deliveries = true
  config.action_mailer.default_url_options = { host: ENV.fetch("MAILER_HOST", "ceramicry.onrender.com") }

  if ENV["SMTP_API_KEY"].present?
    config.action_mailer.delivery_method = :brevo_api
    config.action_mailer.brevo_api_settings = { api_key: ENV["SMTP_API_KEY"] }
  else
    config.action_mailer.delivery_method = :smtp
    config.action_mailer.smtp_settings = {
      address: ENV["SMTP_ADDRESS"],
      port: ENV["SMTP_PORT"],
      domain: "ceramicry.onrender.com",
      user_name: ENV["SMTP_USERNAME"],
      password: ENV["SMTP_PASSWORD"],
      authentication: "login",
      enable_starttls_auto: true,
      open_timeout: 10,
      read_timeout: 15
    }
  end

  # Enable locale fallbacks for I18n (makes lookups for any locale fall back to
  # the I18n.default_locale when a translation cannot be found).
  config.i18n.fallbacks = true

  # Do not dump schema after migrations.
  config.active_record.dump_schema_after_migration = false

  # Only use :id for inspections in production.
  config.active_record.attributes_for_inspect = [ :id ]

  # Host header protection: only the API's own domain(s). Extra hosts can be added with
  # ALLOWED_HOSTS="api.example.com,www.example.com".
  config.hosts = ([ backend_uri.host ] + ENV.fetch("ALLOWED_HOSTS", "").split(",").map(&:strip)).compact_blank.uniq
  config.host_authorization = { exclude: ->(request) { request.path == "/up" } }
end
