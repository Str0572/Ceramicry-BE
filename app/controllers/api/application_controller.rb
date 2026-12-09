module Api
  class ApplicationController < ActionController::Base
    protect_from_forgery with: :null_session

    before_action :authenticate_request

    rescue_from ActiveRecord::RecordNotFound, with: :render_not_found
    rescue_from ActionController::ParameterMissing, with: :render_bad_request
    rescue_from StandardError, with: :render_internal_error

    private

    def authenticate_request
      header = request.headers["Authorization"].presence || request.headers["Token"].presence
      token = header&.split(" ")&.last
      return render json: { success: false, errors: ["Authentication required"] }, status: :unauthorized if token.blank?

      decoded = JwtToken.decode(token)
      unless decoded[:role].in?([nil, "customer"]) && decoded[:user_id].present?
        return render json: { success: false, errors: ["Invalid token"] }, status: :unauthorized
      end

      user = Account.find_by(id: decoded[:user_id])
      unless user&.active_session_allowed?
        return render json: { success: false, errors: ["Account not found or inactive"] }, status: :unauthorized
      end

      if decoded[:tv].present? && user.token_version != decoded[:tv].to_i
        return render json: { success: false, errors: ["Session revoked. Please sign in again."] }, status: :unauthorized
      end

      @decoded = decoded
      @current_user = user
    rescue JWT::ExpiredSignature
      render json: { success: false, errors: ["Token has expired"], code: "TOKEN_EXPIRED" }, status: :unauthorized
    rescue JWT::DecodeError
      render json: { success: false, errors: ["Invalid token"] }, status: :unauthorized
    end

    def optional_current_user
      return @current_user if @current_user

      header = request.headers["Authorization"].presence || request.headers["Token"].presence
      token = header&.split(" ")&.last
      return nil if token.blank?

      decoded = JwtToken.decode(token)
      return nil unless decoded[:role].in?([nil, "customer"]) && decoded[:user_id].present?

      user = Account.find_by(id: decoded[:user_id])
      return nil unless user&.active_session_allowed?
      return nil if decoded[:tv].present? && user.token_version != decoded[:tv].to_i

      @current_user = user
    rescue JWT::DecodeError, JWT::ExpiredSignature
      nil
    end

    def current_user
      @current_user
    end

    def render_not_found(exception = nil)
      render json: { success: false, errors: [exception&.message.presence || "Resource not found"] }, status: :not_found
    end

    def render_bad_request(exception)
      render json: { success: false, errors: [exception.message] }, status: :bad_request
    end

    def render_internal_error(exception)
      Rails.logger.error("[API ERROR] #{exception.class}: #{exception.message}\n#{exception.backtrace&.first(8)&.join("\n")}")
      message = Rails.env.production? ? "An unexpected error occurred. Please try again." : exception.message
      render json: { success: false, errors: [message] }, status: :internal_server_error
    end
  end
end
