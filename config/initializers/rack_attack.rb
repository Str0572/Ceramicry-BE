# Rack::Attack is inserted into the middleware stack by its own Railtie;
# it must NOT also be added with config.middleware.use (that ran every rule twice).
class Rack::Attack
  Rack::Attack.cache.store = Rails.env.test? ? ActiveSupport::Cache::MemoryStore.new : Rails.cache

  API_PREFIX = %r{\A/api(?:/v1)?}

  # Real client IP: ActionDispatch::RemoteIp has already resolved X-Forwarded-For
  # against trusted proxies (Render's load balancer sits on a private network).
  def self.client_ip(req)
    req.env["action_dispatch.remote_ip"].to_s.presence || req.ip
  end

  # Path relative to /api or /api/v1, e.g. "/login".
  def self.api_path(req)
    return nil unless req.path.match?(API_PREFIX)

    req.path.sub(API_PREFIX, "").presence || "/"
  end

  def self.param_from_body(req, key)
    req.params[key].presence || begin
      body = req.body.read
      req.body.rewind
      JSON.parse(body)[key] if body.present?
    rescue JSON::ParserError
      nil
    end
  end

  # Bearer token -> stable per-user key without decoding (enough to separate users).
  def self.auth_key(req)
    header = req.get_header("HTTP_AUTHORIZATION").to_s
    header.start_with?("Bearer ") ? Digest::SHA256.hexdigest(header)[0, 32] : client_ip(req)
  end

  safelist("allow-healthcheck") { |req| req.path == "/up" }

  throttle("req/ip", limit: 300, period: 1.minute) do |req|
    client_ip(req) unless req.path.start_with?("/assets")
  end

  # --- Authentication ---
  throttle("auth/login/ip", limit: 10, period: 1.minute) do |req|
    client_ip(req) if req.post? && (api_path(req) == "/login" || req.path == "/admin/login")
  end

  throttle("auth/login/email", limit: 6, period: 1.minute) do |req|
    if req.post? && api_path(req) == "/login"
      param_from_body(req, "email").to_s.strip.downcase.presence
    elsif req.post? && req.path == "/admin/login"
      req.params.dig("admin_user", "email").to_s.strip.downcase.presence
    end
  end

  throttle("auth/refresh/ip", limit: 30, period: 1.minute) do |req|
    client_ip(req) if req.post? && api_path(req) == "/refresh"
  end

  throttle("auth/signup/ip", limit: 5, period: 10.minutes) do |req|
    client_ip(req) if req.post? && api_path(req) == "/signup"
  end

  throttle("auth/forgot_password/ip", limit: 5, period: 5.minutes) do |req|
    client_ip(req) if req.post? && api_path(req) == "/forgot_password"
  end

  throttle("auth/forgot_password/email", limit: 4, period: 5.minutes) do |req|
    param_from_body(req, "email").to_s.strip.downcase.presence if req.post? && api_path(req) == "/forgot_password"
  end

  throttle("auth/otp_confirmation/ip", limit: 10, period: 5.minutes) do |req|
    client_ip(req) if req.post? && api_path(req) == "/otp_confirmation"
  end

  throttle("auth/otp_confirmation/email", limit: 10, period: 1.hour) do |req|
    param_from_body(req, "email").to_s.strip.downcase.presence if req.post? && api_path(req) == "/otp_confirmation"
  end

  throttle("auth/reset_password/ip", limit: 6, period: 5.minutes) do |req|
    client_ip(req) if req.post? && api_path(req) == "/reset_user_password"
  end

  # Endpoints that check the current password: stop password guessing with a stolen session.
  throttle("auth/password_checks/user", limit: 5, period: 15.minutes) do |req|
    path = api_path(req)
    sensitive = (req.post? && %w[/change_password /account/request_deletion].include?(path)) ||
                (req.delete? && path == "/profile")
    auth_key(req) if sensitive
  end

  throttle("auth/email_verification/user", limit: 10, period: 15.minutes) do |req|
    auth_key(req) if req.post? && api_path(req).to_s.start_with?("/email_verification")
  end

  throttle("cable_ticket/user", limit: 30, period: 1.minute) do |req|
    auth_key(req) if req.post? && api_path(req) == "/cable_ticket"
  end

  # --- Commerce ---
  throttle("checkout/ip", limit: 15, period: 5.minutes) do |req|
    client_ip(req) if req.post? && api_path(req) == "/orders/checkout"
  end

  throttle("coupon_apply/user", limit: 10, period: 5.minutes) do |req|
    auth_key(req) if req.post? && api_path(req).to_s.match?(%r{\A/cart/coupon\z|\A/offers/[^/]+/apply\z})
  end

  throttle("cart_writes/user", limit: 60, period: 1.minute) do |req|
    auth_key(req) if !req.get? && api_path(req).to_s.start_with?("/cart")
  end

  throttle("reviews/user", limit: 5, period: 10.minutes) do |req|
    auth_key(req) if req.post? && api_path(req).to_s.match?(%r{\A/products/[^/]+/reviews\z})
  end

  throttle("returns/user", limit: 10, period: 10.minutes) do |req|
    auth_key(req) if req.post? && api_path(req) == "/returns"
  end

  # --- Public forms & tracking ---
  throttle("contact/ip", limit: 5, period: 10.minutes) do |req|
    client_ip(req) if req.post? && api_path(req) == "/contact"
  end

  throttle("subscribes/ip", limit: 5, period: 10.minutes) do |req|
    client_ip(req) if req.post? && api_path(req).to_s.start_with?("/subscribes")
  end

  throttle("recently_viewed/ip", limit: 60, period: 1.minute) do |req|
    client_ip(req) if req.post? && api_path(req) == "/recently_viewed"
  end

  throttle("search/ip", limit: 90, period: 1.minute) do |req|
    client_ip(req) if req.get? && api_path(req).to_s.start_with?("/products")
  end

  throttle("serviceability/ip", limit: 60, period: 1.minute) do |req|
    client_ip(req) if req.get? && api_path(req) == "/serviceability/check"
  end

  throttle("support/tickets/ip", limit: 15, period: 10.minutes) do |req|
    client_ip(req) if req.post? && api_path(req).to_s.start_with?("/support/tickets")
  end

  throttle("marketing_clicks/ip", limit: 30, period: 1.minute) do |req|
    client_ip(req) if req.post? && api_path(req).to_s.start_with?("/marketing/")
  end

  self.throttled_responder = lambda do |request|
    match_data = request.env["rack.attack.match_data"] || {}
    retry_after = (match_data[:period] || 60).to_i
    body = {
      success: false,
      errors: [ { code: "rate_limited", message: "Too many requests. Please wait #{retry_after} seconds and try again." } ]
    }.to_json

    [ 429, { "Content-Type" => "application/json", "Retry-After" => retry_after.to_s }, [ body ] ]
  end
end
