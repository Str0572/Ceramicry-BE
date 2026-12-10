module Api
  class ApplicationController < ActionController::API
    include ApiResponse

    before_action :authenticate_request

    # Rails checks rescue_from handlers from the bottom up, so the generic
    # StandardError handler must be declared first and the specific ones after it.
    rescue_from StandardError, with: :render_internal_error
    rescue_from ActiveRecord::RecordInvalid, with: :render_record_invalid
    rescue_from ActionController::ParameterMissing, with: :render_bad_request
    rescue_from ActiveRecord::RecordNotFound, with: :render_not_found
    rescue_from ApiResponse::ApiError, with: :render_api_error

    private

    def authenticate_request
      user, error = resolve_user_from_token(raise_on_expired: true)
      return render_error(error[:message], status: :unauthorized, code: error[:code]) if error

      @current_user = user
    end

    def optional_current_user
      return @current_user if @current_user

      user, _error = resolve_user_from_token(raise_on_expired: false)
      @current_user = user
    end

    # Only the standard Authorization: Bearer <token> header is accepted.
    def bearer_token
      header = request.authorization.to_s
      return nil unless header.start_with?("Bearer ")

      header.delete_prefix("Bearer ").strip.presence
    end

    def resolve_user_from_token(raise_on_expired:)
      token = bearer_token
      return [ nil, { code: "auth_required", message: "Authentication required" } ] if token.blank?

      decoded = JwtToken.decode(token)
      unless decoded[:role] == "customer" && decoded[:user_id].present? && decoded.key?(:tv)
        return [ nil, { code: "invalid_token", message: "Invalid token" } ]
      end

      user = Account.find_by(id: decoded[:user_id])
      unless user&.active_session_allowed?
        return [ nil, { code: "account_inactive", message: "Account not found or inactive" } ]
      end

      if user.token_version != decoded[:tv].to_i
        return [ nil, { code: "session_revoked", message: "Session revoked. Please sign in again." } ]
      end

      [ user, nil ]
    rescue JWT::ExpiredSignature
      [ nil, { code: "TOKEN_EXPIRED", message: "Token has expired" } ]
    rescue JWT::DecodeError
      [ nil, { code: "invalid_token", message: "Invalid token" } ]
    end

    def current_user
      @current_user
    end

    def require_verified_email!
      return if current_user&.email_verified?

      render_error("Please verify your email address to continue.", status: :forbidden, code: "email_not_verified")
    end

    def bot_request?
      request.user_agent.to_s.match?(/bot|crawl|spider|slurp|facebookexternalhit|preview|headless/i)
    end

    def render_not_found(exception = nil)
      model = exception.respond_to?(:model) && exception.model.present? ? exception.model.to_s.underscore.humanize : "Resource"
      render_error("#{model} not found", status: :not_found, code: "not_found")
    end

    def render_bad_request(exception)
      render_error(exception.message, status: :bad_request, code: "bad_request")
    end

    def render_record_invalid(exception)
      render_record_errors(exception.record)
    end

    def render_api_error(exception)
      render_error(exception.message, status: exception.status, code: exception.code, field: exception.field)
    end

    def render_internal_error(exception)
      Rails.logger.error("[API ERROR] #{exception.class}: #{exception.message}\n#{exception.backtrace&.first(8)&.join("\n")}")
      Sentry.capture_exception(exception) if defined?(Sentry) && Sentry.initialized?
      message = Rails.env.production? ? "An unexpected error occurred. Please try again." : exception.message
      render_error(message, status: :internal_server_error, code: "internal_error")
    end
  end
end
