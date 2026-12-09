module Api
  class AuthController < ApplicationController
    skip_before_action :authenticate_request, only: [:login, :refresh, :logout]

    def login
      email = params[:email].to_s.strip.downcase
      user = Account.find_by(email: email)

      unless user&.authenticate(params[:password].to_s)
        return render json: { success: false, errors: ["Invalid email or password"] }, status: :unauthorized
      end

      unless user.active_session_allowed?
        return render json: { success: false, errors: ["Your account has been disabled. Please contact support."] }, status: :forbidden
      end

      access_token = JwtToken.encode(user_id: user.id, role: "customer", tv: user.token_version)
      refresh_token = RefreshTokenService.issue_for(user, request: request)
      guest_token = params[:guest_token].presence || request.headers["X-Guest-Token"].presence
      RecentlyViewedProduct.merge_guest_history!(guest_token: guest_token, account: user) if guest_token.present?

      render json: {
        success: true,
        id: user.id,
        name: user.full_name,
        email: user.email,
        token: access_token,
        refresh_token: refresh_token,
        expires_in: JwtToken::ACCESS_TOKEN_TTL.to_i,
        message: "Signed in successfully."
      }, status: :ok
    end

    def refresh
      raw_token = params[:refresh_token].presence || request.headers["X-Refresh-Token"].presence
      result = RefreshTokenService.rotate(raw_token, request: request)

      unless result && result[:owner].is_a?(Account)
        return render json: { success: false, errors: ["Session expired. Please sign in again."] }, status: :unauthorized
      end

      user = result[:owner]
      access_token = JwtToken.encode(user_id: user.id, role: "customer", tv: user.token_version)

      render json: {
        success: true,
        token: access_token,
        refresh_token: result[:refresh_token],
        expires_in: JwtToken::ACCESS_TOKEN_TTL.to_i
      }, status: :ok
    end

    def logout
      raw_token = params[:refresh_token].presence || request.headers["X-Refresh-Token"].presence
      RefreshTokenService.revoke(raw_token) if raw_token.present?

      render json: { success: true, message: "Signed out successfully." }, status: :ok
    end
  end
end
