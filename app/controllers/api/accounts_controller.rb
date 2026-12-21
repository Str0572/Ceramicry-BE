require "digest"

module Api
  class AccountsController < ApplicationController
    skip_before_action :authenticate_request, only: [ :signup, :forgot_password, :otp_confirmation, :reset_user_password ]

    OTP_MAX_ATTEMPTS = 5
    OTP_LOCK_DURATION = 15.minutes
    OTP_TTL = 10.minutes
    OTP_RESEND_INTERVAL = 1.minute
    RESET_TOKEN_TTL = 10.minutes

    FORGOT_PASSWORD_MESSAGE = "If an account with this email exists, an OTP has been sent.".freeze
    INVALID_OTP_MESSAGE = "Invalid or expired OTP. Please request a new one and try again.".freeze
    INVALID_RESET_MESSAGE = "Invalid or expired reset request. Please verify the OTP again.".freeze

    def signup
      user = Account.new(account_params)
      return render_record_errors(user) unless user.save

      guest_token = params[:guest_token].presence || request.headers["X-Guest-Token"].presence
      RecentlyViewedProduct.merge_guest_history!(guest_token: guest_token, account: user) if guest_token.present?

      render_success(
        {
          token: JwtToken.encode(user_id: user.id, role: "customer", tv: user.token_version),
          refresh_token: RefreshTokenService.issue_for(user, request: request),
          expires_in: JwtToken::ACCESS_TOKEN_TTL.to_i,
          user: { id: user.id, full_name: user.full_name, email: user.email, email_verified: user.email_verified? }
        },
        message: "Account created. We have emailed you a 6-digit code to verify your email address.",
        status: :created
      )
    end

    def profile
      account = Account.includes(:addresses).find(current_user.id)
      render_success(AccountSerializer.new(account))
    end

    def update_profile
      return render_record_errors(current_user) unless current_user.update(update_params)

      render_success(AccountSerializer.new(current_user), message: "Profile updated successfully")
    end

    # DELETE /profile and POST /account/request_deletion share one flow:
    # personal data is anonymised, statutory tax records are kept.
    def destroy_profile
      request_deletion
    end

    def request_deletion
      if params[:password].blank?
        return render_error("Password confirmation is required", code: "password_required", field: "password")
      end
      unless current_user.authenticate(params[:password].to_s)
        return render_error("Incorrect password", status: :unauthorized, code: "invalid_password", field: "password")
      end

      blockers = current_user.deletion_blockers
      if blockers.any?
        return render_error("Your account cannot be deleted yet: #{blockers.join('; ')}. Please wait until they are completed.",
                            code: "deletion_blocked")
      end

      AuditLog.record!(action: "account_deletion_requested", resource: current_user, actor: current_user, ip_address: request.remote_ip)
      address = current_user.email
      current_user.anonymize_and_deactivate!
      # The address is wiped by the line above, so the confirmation goes to the copy kept before it.
      NotificationMailer.generic_notification(
        address, "Account Deletion Confirmation - Ceramicry",
        "As requested, your account has been closed and your personal details have been removed. Tax invoices remain on record as required by law. If you did not request this, please contact our support team immediately."
      ).deliver_later if address.present?
      render_success(nil, message: "Your account has been deactivated and personal details anonymized. Statutory tax invoices remain retained as required by law.")
    end

    def export_data
      render_success(current_user.export_personal_data, message: "Personal data exported")
    end

    def request_email_verification
      return render_success({ email_verified: true }, message: "Your email is already verified.") if current_user.email_verified?

      if current_user.email_verification_sent_at.present? && current_user.email_verification_sent_at > OTP_RESEND_INTERVAL.ago
        return render_error("A code was sent recently. Please wait a minute before requesting another.", status: :too_many_requests, code: "otp_recently_sent")
      end

      current_user.send_email_verification!
      render_success({ email_verified: false }, message: "We have emailed you a new 6-digit verification code.")
    end

    def confirm_email_verification
      case current_user.confirm_email_verification!(params[:otp])
      when :verified, :already_verified
        render_success({ email_verified: true }, message: "Email verified successfully.")
      when :locked
        render_error("Too many incorrect attempts. Please request a new code.", status: :too_many_requests, code: "otp_locked")
      else
        render_error("Invalid or expired code. Please check the code or request a new one.", code: "invalid_otp", field: "otp")
      end
    end

    # Always answers the same way, whether or not the email exists, is locked or was just sent an OTP.
    def forgot_password
      email = params[:email].to_s.strip.downcase
      return render_error("Email is required", code: "email_required", field: "email") if email.blank?

      user = Account.find_by(email: email, deleted_at: nil)
      send_reset_otp(user) if user&.active_session_allowed?

      render_success(nil, message: FORGOT_PASSWORD_MESSAGE)
    end

    def otp_confirmation
      email = params[:email].to_s.strip.downcase
      otp = params[:otp].to_s.strip
      return render_error("Email and OTP are required", code: "otp_required") if otp.blank? || email.blank?

      user = Account.find_by(email: email, deleted_at: nil)
      return render_error(INVALID_OTP_MESSAGE, code: "invalid_otp") unless user && otp_check_allowed?(user)

      stored = user.otp_pin.to_s
      valid_otp = stored.present? && stored.bytesize == otp.bytesize && ActiveSupport::SecurityUtils.secure_compare(stored, otp)
      unless valid_otp
        attempts = user.otp_attempts + 1
        lock_until = attempts >= OTP_MAX_ATTEMPTS ? OTP_LOCK_DURATION.from_now : nil
        user.update_columns(otp_attempts: attempts, otp_locked_until: lock_until)
        return render_error(INVALID_OTP_MESSAGE, code: "invalid_otp")
      end

      raw_reset_token = SecureRandom.urlsafe_base64(32)
      user.update_columns(
        reset_password_token: Digest::SHA256.hexdigest(raw_reset_token),
        reset_password_sent_at: Time.current,
        otp_pin: nil,
        otp_sent_at: nil,
        otp_attempts: 0,
        otp_locked_until: nil
      )
      # Verifying an OTP sent to the inbox also proves ownership of the email.
      user.update_columns(email_verified_at: Time.current) unless user.email_verified?

      render_success({ reset_token: raw_reset_token }, message: "OTP verified successfully.")
    end

    def reset_user_password
      email = params[:email].to_s.strip.downcase
      raw_token = params[:reset_token].to_s.strip
      new_password = params[:new_password].to_s
      confirmation = params[:password_confirmation].to_s

      if email.blank? || raw_token.blank? || new_password.blank? || confirmation.blank?
        return render_error("Email, verification token, and passwords are required", code: "missing_fields")
      end

      user = Account.find_by(email: email, deleted_at: nil)
      unless user && user.reset_password_token.present? && user.reset_password_sent_at.present? &&
             user.reset_password_sent_at >= RESET_TOKEN_TTL.ago &&
             ActiveSupport::SecurityUtils.secure_compare(user.reset_password_token, Digest::SHA256.hexdigest(raw_token))
        return render_error(INVALID_RESET_MESSAGE, code: "invalid_reset_token")
      end

      if user.update(password: new_password, password_confirmation: confirmation, reset_password_token: nil, reset_password_sent_at: nil)
        user.revoke_all_tokens!
        user.reset_failed_logins!
        render_success(nil, message: "Password reset successfully. Please sign in with your new password.")
      else
        render_record_errors(user)
      end
    end

    def change_password
      unless current_user.authenticate(params[:current_password].to_s)
        return render_error("Incorrect current password", code: "invalid_password", field: "current_password")
      end

      unless current_user.update(password: params[:new_password], password_confirmation: params[:confirm_password])
        return render_record_errors(current_user)
      end

      current_user.revoke_all_tokens!
      render_success(
        {
          token: JwtToken.encode(user_id: current_user.id, role: "customer", tv: current_user.token_version),
          refresh_token: RefreshTokenService.issue_for(current_user, request: request),
          expires_in: JwtToken::ACCESS_TOKEN_TTL.to_i
        },
        message: "Password updated successfully"
      )
    end

    private

    # Sends a reset OTP unless one went out in the last minute or the account is locked.
    # Attempt counters are NOT reset here, so requesting new OTPs never buys extra guesses.
    def send_reset_otp(user)
      return if user.otp_locked_until.present? && user.otp_locked_until > Time.current
      return if user.otp_sent_at.present? && user.otp_sent_at > OTP_RESEND_INTERVAL.ago

      otp = SecureRandom.random_number(100_000..999_999).to_s
      user.update!(otp_pin: otp, otp_sent_at: Time.current, reset_password_token: nil, reset_password_sent_at: nil)
      NotificationMailer.with(account: user, otp: otp).email_otp_send.deliver_later
    end

    def otp_check_allowed?(user)
      if user.otp_locked_until.present?
        return false if user.otp_locked_until > Time.current

        # Lock has expired: start a fresh attempt window.
        user.update_columns(otp_attempts: 0, otp_locked_until: nil)
      end
      return false if user.otp_attempts >= OTP_MAX_ATTEMPTS

      user.otp_pin.present? && user.otp_sent_at.present? && user.otp_sent_at >= OTP_TTL.ago
    end

    def account_params
      params.require(:account).permit(:full_name, :email, :password, :password_confirmation, :mobile)
    end

    def update_params
      params.require(:account).permit(:full_name, :mobile)
    end
  end
end
