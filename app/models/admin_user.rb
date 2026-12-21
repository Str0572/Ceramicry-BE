class AdminUser < ApplicationRecord
  devise :database_authenticatable,
         :recoverable, :rememberable, :validatable, :timeoutable

  has_many :admin_login_histories, dependent: :destroy
  has_many :assigned_tickets, class_name: "SupportTicket", foreign_key: :assigned_admin_id, dependent: :nullify

  # Audit trail only: failed sign-ins are recorded, accounts are never locked.
  def record_failed_login!(ip:, user_agent: nil, reason: "Invalid credentials")
    AdminLoginHistory.create!(
      admin_user: self,
      email: email,
      ip_address: ip,
      user_agent: user_agent,
      status: "failed",
      suspicious: false,
      failure_reason: reason,
      logged_in_at: Time.current
    )
  end

  def record_successful_login!(ip:, user_agent: nil)
    suspicious = last_login_ip.present? && last_login_ip != ip
    update_columns(last_login_ip: ip, last_login_at: Time.current)
    AdminLoginHistory.create!(
      admin_user: self,
      email: email,
      ip_address: ip,
      user_agent: user_agent,
      status: suspicious ? "suspicious" : "success",
      suspicious: suspicious,
      logged_in_at: Time.current
    )
  end
end
