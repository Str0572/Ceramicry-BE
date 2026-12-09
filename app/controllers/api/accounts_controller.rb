require "digest"

module Api
  class AccountsController < ApplicationController
    skip_before_action :authenticate_request, only: [:signup, :forgot_password, :otp_confirmation, :reset_user_password]
    before_action :authorize_account_owner, only: [:show, :update, :destroy]

    OTP_MAX_ATTEMPTS = 5
    OTP_LOCK_DURATION = 15.minutes
    OTP_TTL = 10.minutes
    RESET_TOKEN_TTL = 10.minutes

    def signup
      user = Account.new(account_params)
      if user.save
        guest_token = params[:guest_token].presence || request.headers["X-Guest-Token"].presence
        RecentlyViewedProduct.merge_guest_history!(guest_token: guest_token, account: user) if guest_token.present?
        access_token = JwtToken.encode(user_id: user.id, role: "customer", tv: user.token_version)
        refresh_token = RefreshTokenService.issue_for(user, request: request)
        render json: {
          success: true,
          message: "Account created successfully.",
          token: access_token,
          refresh_token: refresh_token,
          expires_in: JwtToken::ACCESS_TOKEN_TTL.to_i,
          account: user.slice(:id, :full_name, :email)
        }, status: :created
      else
        render json: { success: false, errors: user.errors.full_messages }, status: :unprocessable_entity
      end
    end

    def export_data
      render json: {
        success: true,
        data: current_user.export_personal_data,
        message: "Personal data exported"
      }, status: :ok
    end

    def request_deletion
      if params[:password].blank?
        return render json: { success: false, errors: ["Password confirmation is required"] }, status: :unprocessable_entity
      end
      unless current_user.authenticate(params[:password].to_s)
        return render json: { success: false, errors: ["Incorrect password"] }, status: :unauthorized
      end

      current_user.anonymize_and_deactivate!
      AuditLog.record!(
        action: "account_deletion_requested",
        resource: current_user,
        actor: current_user,
        ip_address: request.remote_ip
      )
      render json: {
        success: true,
        message: "Your account has been deactivated and personal details anonymized. Statutory tax invoices remain retained as required by law."
      }, status: :ok
    end

    def profile
      account = Account.includes(:addresses).find(current_user.id)
      render json: {
        success: true,
        data: AccountSerializer.new(account).serializable_hash,
        message: "Profile fetched successfully"
      }, status: :ok
    end

    def update_profile
      if current_user.update(update_params)
        render json: {
          success: true,
          data: AccountSerializer.new(current_user).serializable_hash,
          message: "Profile updated successfully"
        }, status: :ok
      else
        render json: { success: false, errors: current_user.errors.full_messages }, status: :unprocessable_entity
      end
    end

    def destroy_profile
      destroy_account_record(current_user)
    end

    def show
      account = Account.includes(:addresses).find(current_user.id)
      render json: {
        success: true,
        data: AccountSerializer.new(account).serializable_hash,
        message: "User details fetched successfully"
      }, status: :ok
    end

    def update
      if current_user.update(update_params)
        render json: {
          success: true,
          data: AccountSerializer.new(current_user).serializable_hash,
          message: "Profile updated successfully"
        }, status: :ok
      else
        render json: { success: false, errors: current_user.errors.full_messages }, status: :unprocessable_entity
      end
    end

    def destroy
      destroy_account_record(current_user)
    end

    def forgot_password
      email = params[:email].to_s.strip.downcase
      if email.blank?
        return render json: { success: false, errors: ["Email is required"] }, status: :unprocessable_entity
      end

      user = Account.find_by(email: email)
      unless user&.active_session_allowed?
        return render json: {
          success: true,
          message: "If an account with this email exists, an OTP has been sent."
        }, status: :ok
      end

      if user.otp_locked_until.present? && user.otp_locked_until > Time.current
        return render json: {
          success: false,
          errors: ["Too many failed OTP attempts. Please try again after 15 minutes."]
        }, status: :too_many_requests
      end

      if user.otp_sent_at.present? && user.otp_sent_at > 1.minute.ago
        return render json: {
          success: false,
          errors: ["OTP already sent recently. Please wait a minute before requesting another."]
        }, status: :too_many_requests
      end

      otp = SecureRandom.random_number(100_000..999_999).to_s
      if user.update(
        otp_pin: otp,
        otp_sent_at: Time.current,
        otp_attempts: 0,
        otp_locked_until: nil,
        reset_password_token: nil,
        reset_password_sent_at: nil
      )
        NotificationMailer.with(account: user, otp: otp).email_otp_send.deliver_later
        render json: {
          success: true,
          message: "If an account with this email exists, an OTP has been sent."
        }, status: :ok
      else
        render json: { success: false, errors: user.errors.full_messages }, status: :unprocessable_entity
      end
    end

    def otp_confirmation
      email = params[:email].to_s.strip.downcase
      otp = params[:otp].to_s.strip
      if otp.blank? || email.blank?
        return render json: { success: false, errors: ["Email and OTP are required"] }, status: :unprocessable_entity
      end

      user = Account.find_by(email: email)
      return render json: { success: false, errors: ["Invalid email or OTP"] }, status: :unprocessable_entity unless user

      if user.otp_locked_until.present? && user.otp_locked_until > Time.current
        return render json: { success: false, errors: ["Too many failed OTP attempts. Please try again later."] }, status: :too_many_requests
      end

      if user.otp_pin.blank? || user.otp_sent_at.blank? || user.otp_sent_at < OTP_TTL.ago
        return render json: { success: false, errors: ["OTP expired. Please request a new one."] }, status: :unprocessable_entity
      end

      stored = user.otp_pin.to_s
      valid_otp = stored.bytesize == otp.bytesize && ActiveSupport::SecurityUtils.secure_compare(stored, otp)
      unless valid_otp
        attempts = user.otp_attempts + 1
        lock_until = attempts >= OTP_MAX_ATTEMPTS ? OTP_LOCK_DURATION.from_now : nil
        user.update_columns(otp_attempts: attempts, otp_locked_until: lock_until)
        return render json: { success: false, errors: ["Invalid OTP"] }, status: :unprocessable_entity
      end

      raw_reset_token = SecureRandom.urlsafe_base64(32)
      user.update!(
        reset_password_token: Digest::SHA256.hexdigest(raw_reset_token),
        reset_password_sent_at: Time.current,
        otp_pin: nil,
        otp_sent_at: nil,
        otp_attempts: 0,
        otp_locked_until: nil
      )

      render json: {
        success: true,
        reset_token: raw_reset_token,
        message: "OTP verified successfully."
      }, status: :ok
    end

    def reset_user_password
      email = params[:email].to_s.strip.downcase
      raw_token = params[:reset_token].to_s.strip
      new_password = params[:new_password].to_s
      confirmation = params[:password_confirmation].to_s

      if email.blank? || raw_token.blank? || new_password.blank? || confirmation.blank?
        return render json: { success: false, errors: ["Email, verification token, and passwords are required"] }, status: :unprocessable_entity
      end

      user = Account.find_by(email: email)
      return render json: { success: false, errors: ["Invalid or expired reset request"] }, status: :unprocessable_entity unless user

      if user.reset_password_token.blank? || user.reset_password_sent_at.blank? || user.reset_password_sent_at < RESET_TOKEN_TTL.ago
        return render json: { success: false, errors: ["Reset request expired. Please verify OTP again."] }, status: :unprocessable_entity
      end

      provided_digest = Digest::SHA256.hexdigest(raw_token)
      unless ActiveSupport::SecurityUtils.secure_compare(user.reset_password_token, provided_digest)
        return render json: { success: false, errors: ["Invalid reset verification token"] }, status: :unauthorized
      end

      if user.update(
        password: new_password,
        password_confirmation: confirmation,
        reset_password_token: nil,
        reset_password_sent_at: nil
      )
        user.revoke_all_tokens!
        render json: { success: true, message: "Password reset successfully" }, status: :ok
      else
        render json: { success: false, errors: user.errors.full_messages }, status: :unprocessable_entity
      end
    end

    def change_password
      unless current_user.authenticate(params[:current_password].to_s)
        return render json: { success: false, errors: ["Incorrect current password"] }, status: :unprocessable_entity
      end

      if current_user.update(password: params[:new_password], password_confirmation: params[:confirm_password])
        current_user.revoke_all_tokens!
        new_token = JwtToken.encode(user_id: current_user.id, role: "customer", tv: current_user.token_version)
        new_refresh = RefreshTokenService.issue_for(current_user, request: request)
        render json: {
          success: true,
          token: new_token,
          refresh_token: new_refresh,
          message: "Password updated successfully"
        }, status: :ok
      else
        render json: { success: false, errors: current_user.errors.full_messages }, status: :unprocessable_entity
      end
    end

    private

    def authorize_account_owner
      return if params[:id].to_i == current_user.id

      render json: { success: false, errors: ["You are not authorized to access this account"] }, status: :forbidden
    end

    def destroy_account_record(account)
      if params[:password].blank?
        return render json: { success: false, errors: ["Password is required"] }, status: :unprocessable_entity
      end

      unless account.authenticate(params[:password].to_s)
        return render json: { success: false, errors: ["Incorrect password"] }, status: :unauthorized
      end

      account.revoke_all_tokens!
      if account.destroy
        render json: { success: true, message: "Account deleted successfully" }, status: :ok
      else
        render json: { success: false, errors: ["Unable to delete account"] }, status: :unprocessable_entity
      end
    end

    def account_params
      params.require(:account).permit(:full_name, :email, :password, :password_confirmation, :mobile)
    end

    def update_params
      params.require(:account).permit(:full_name, :mobile)
    end
  end
end
