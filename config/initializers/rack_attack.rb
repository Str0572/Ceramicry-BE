class Rack::Attack
  Rack::Attack.cache.store = Rails.env.test? ? ActiveSupport::Cache::MemoryStore.new : Rails.cache

  safelist("allow-healthcheck") do |req|
    req.path == "/up"
  end

  throttle("req/ip", limit: 180, period: 1.minute) do |req|
    req.ip unless req.path.start_with?("/assets")
  end

  throttle("auth/login/ip", limit: 10, period: 1.minute) do |req|
    req.ip if req.post? && ["/api/login", "/api/agents/login", "/admin/login"].include?(req.path)
  end

  throttle("auth/login/email", limit: 6, period: 1.minute) do |req|
    if req.post? && ["/api/login", "/api/agents/login"].include?(req.path)
      email = req.params["email"].presence || (JSON.parse(req.body.read)["email"] rescue nil).tap { req.body.rewind }
      email.to_s.strip.downcase.presence
    end
  end

  throttle("auth/signup/ip", limit: 5, period: 10.minutes) do |req|
    req.ip if req.post? && req.path == "/api/signup"
  end

  throttle("auth/forgot_password/ip", limit: 5, period: 5.minutes) do |req|
    req.ip if req.post? && req.path == "/api/forgot_password"
  end

  throttle("auth/otp_confirmation/ip", limit: 10, period: 5.minutes) do |req|
    req.ip if req.post? && req.path == "/api/otp_confirmation"
  end

  throttle("auth/reset_password/ip", limit: 6, period: 5.minutes) do |req|
    req.ip if req.post? && req.path == "/api/reset_user_password"
  end

  throttle("auth/forgot_password/email", limit: 4, period: 5.minutes) do |req|
    if req.post? && req.path == "/api/forgot_password"
      email = req.params["email"].presence || (JSON.parse(req.body.read)["email"] rescue nil).tap { req.body.rewind }
      email.to_s.strip.downcase.presence
    end
  end

  throttle("checkout/ip", limit: 15, period: 5.minutes) do |req|
    req.ip if req.post? && req.path == "/api/orders/checkout"
  end

  throttle("contact/ip", limit: 5, period: 10.minutes) do |req|
    req.ip if req.post? && req.path == "/api/contact"
  end

  throttle("search/ip", limit: 90, period: 1.minute) do |req|
    req.ip if req.get? && req.path.start_with?("/api/products")
  end

  throttle("serviceability/ip", limit: 60, period: 1.minute) do |req|
    req.ip if req.get? && req.path == "/api/serviceability/check"
  end

  throttle("support/tickets/ip", limit: 15, period: 10.minutes) do |req|
    req.ip if req.post? && req.path.start_with?("/api/support/tickets")
  end

  self.throttled_responder = lambda do |request|
    match_data = request.env["rack.attack.match_data"] || {}
    retry_after = (match_data[:period] || 60).to_i
    body = {
      success: false,
      errors: ["Too many requests. Please wait #{retry_after} seconds and try again."],
      retry_after: retry_after
    }.to_json

    [
      429,
      {
        "Content-Type" => "application/json",
        "Retry-After" => retry_after.to_s
      },
      [body]
    ]
  end
end
