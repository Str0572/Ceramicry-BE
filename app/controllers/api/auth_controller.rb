module Api
  class AuthController < ApplicationController
    skip_before_action :authenticate_request, only: [ :login, :refresh, :logout ]

    GENERIC_LOGIN_ERROR = "Invalid email or password".freeze

    def login
      email = params[:email].to_s.strip.downcase
      user = Account.find_by(email: email, deleted_at: nil)

      if user&.login_locked?
        wait = ((user.login_locked_until - Time.current) / 60.0).ceil
        return render_error("Too many failed sign-in attempts. Please try again in #{wait} minute(s).",
                            status: :too_many_requests, code: "login_locked")
      end

      unless user&.authenticate(params[:password].to_s)
        user&.register_failed_login!
        return render_error(GENERIC_LOGIN_ERROR, status: :unauthorized, code: "invalid_credentials")
      end

      unless user.active_session_allowed?
        return render_error("Your account has been disabled. Please contact support.", status: :forbidden, code: "account_disabled")
      end

      user.reset_failed_logins!
      merge_guest_history(user)
      render_success(session_payload(user), message: "Signed in successfully.")
    end

    def refresh
      raw_token = params[:refresh_token].presence || request.headers["X-Refresh-Token"].presence
      result = RefreshTokenService.rotate(raw_token, request: request)

      unless result && result[:owner].is_a?(Account)
        return render_error("Session expired. Please sign in again.", status: :unauthorized, code: "session_expired")
      end

      user = result[:owner]
      render_success(
        {
          token: JwtToken.encode(user_id: user.id, role: "customer", tv: user.token_version),
          refresh_token: result[:refresh_token],
          expires_in: JwtToken::ACCESS_TOKEN_TTL.to_i,
          user: user_summary(user)
        }
      )
    end

    def logout
      raw_token = params[:refresh_token].presence || request.headers["X-Refresh-Token"].presence
      RefreshTokenService.revoke(raw_token) if raw_token.present?
      render_success(nil, message: "Signed out successfully.")
    end

    # Short-lived, single-purpose ticket for the WebSocket connection so the
    # long-lived credentials never appear in a URL.
    def cable_ticket
      render_success({ ticket: CableTicket.issue(current_user), expires_in: CableTicket::TTL.to_i })
    end

    private

    def merge_guest_history(user)
      guest_token = params[:guest_token].presence || request.headers["X-Guest-Token"].presence
      RecentlyViewedProduct.merge_guest_history!(guest_token: guest_token, account: user) if guest_token.present?
    end

    def session_payload(user)
      {
        token: JwtToken.encode(user_id: user.id, role: "customer", tv: user.token_version),
        refresh_token: RefreshTokenService.issue_for(user, request: request),
        expires_in: JwtToken::ACCESS_TOKEN_TTL.to_i,
        user: user_summary(user)
      }
    end

    def user_summary(user)
      { id: user.id, full_name: user.full_name, email: user.email, email_verified: user.email_verified? }
    end
  end
end
