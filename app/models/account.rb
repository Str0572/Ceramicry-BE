class Account < ApplicationRecord
  has_secure_password
  acts_as_paranoid

  encrypts :otp_pin
  encrypts :email_verification_otp

  LOGIN_LOCK_THRESHOLD = 10
  MAX_LOGIN_LOCK = 60.minutes
  EMAIL_OTP_TTL = 10.minutes
  EMAIL_OTP_MAX_ATTEMPTS = 5

  # Archived addresses stay attached to past orders but are hidden from the customer.
  has_many :addresses, -> { where(archived_at: nil) }, dependent: :destroy
  has_many :all_addresses, class_name: "Address", dependent: :destroy
  has_one :cart, dependent: :destroy
  has_many :cart_items, through: :cart
  has_many :orders
  has_many :order_statuses, through: :orders
  has_many :reviews, dependent: :destroy
  has_many :offer_usages, dependent: :destroy
  has_many :offers, through: :offer_usages
  has_many :refresh_tokens, as: :tokenable, dependent: :destroy
  has_many :recently_viewed_products, dependent: :destroy
  has_many :support_tickets, dependent: :destroy
  has_many :notifications, dependent: :destroy
  has_one :notification_preference, dependent: :destroy
  has_many :return_requests
  has_many :payment_transactions
  has_many :abandoned_cart_events, dependent: :destroy

  before_validation :normalize_fields

  validates :full_name, presence: true, length: { minimum: 2, maximum: 80 }
  validates :full_name, format: { with: /\A[\p{L}\p{M}][\p{L}\p{M} .'\-]*\z/u, message: "may only contain letters, spaces, apostrophes, dots and hyphens" }
  validates :email, presence: true, uniqueness: { case_sensitive: false, conditions: -> { where(deleted_at: nil) } }, format: { with: URI::MailTo::EMAIL_REGEXP }
  validates :mobile, format: { with: /\A[+]?[0-9]{10,15}\z/, message: "must be a valid 10 to 15 digit phone number" }, allow_blank: true

  validates :password, presence: true, length: { minimum: 8, maximum: 72 }, if: :password_required?
  validates :password, format: {
    with: /\A(?=.*[a-z])(?=.*[A-Z])(?=.*\d)(?=.*[\W_]).+\z/,
    message: "must include uppercase, lowercase, digit, and special character"
  }, allow_blank: true, if: :password_required?

  validate :passwords_match, if: :password_required?

  after_create :create_default_cart
  after_create :create_default_notification_preference
  after_create_commit :send_account_created_email
  after_update_commit :send_password_updated_email, if: :saved_change_to_password_digest?

  def password_required?
    new_record? || password.present? || password_confirmation.present?
  end

  def active_session_allowed?
    status? && deleted_at.nil? && anonymized_at.nil?
  end

  def email_verified?
    email_verified_at.present?
  end

  def login_locked?
    login_locked_until.present? && login_locked_until > Time.current
  end

  # Progressive lock: after 10 failures the account is locked for 1 min, then 2, 4 ... up to 60 min.
  def register_failed_login!
    attempts = failed_login_attempts.to_i + 1
    lock_until = nil
    if attempts >= LOGIN_LOCK_THRESHOLD
      minutes = 2**(attempts - LOGIN_LOCK_THRESHOLD)
      lock_until = [ minutes.minutes, MAX_LOGIN_LOCK ].min.from_now
    end
    update_columns(failed_login_attempts: attempts, login_locked_until: lock_until)
  end

  def reset_failed_logins!
    return if failed_login_attempts.zero? && login_locked_until.nil?

    update_columns(failed_login_attempts: 0, login_locked_until: nil)
  end

  # Generates and emails a fresh 6-digit email verification code.
  def send_email_verification!
    otp = SecureRandom.random_number(100_000..999_999).to_s
    update_columns(
      email_verification_otp: otp, # update_columns encrypts via the attribute type
      email_verification_sent_at: Time.current,
      email_verification_attempts: 0
    )
    NotificationMailer.with(account: self, otp: otp).email_verification_otp.deliver_later
    otp
  end

  def confirm_email_verification!(code)
    return :already_verified if email_verified?
    return :locked if email_verification_attempts >= EMAIL_OTP_MAX_ATTEMPTS
    return :expired if email_verification_otp.blank? || email_verification_sent_at.blank? || email_verification_sent_at < EMAIL_OTP_TTL.ago

    stored = email_verification_otp.to_s
    provided = code.to_s.strip
    if stored.bytesize == provided.bytesize && ActiveSupport::SecurityUtils.secure_compare(stored, provided)
      update_columns(email_verified_at: Time.current, email_verification_otp: nil, email_verification_attempts: 0)
      :verified
    else
      update_columns(email_verification_attempts: email_verification_attempts + 1)
      :invalid
    end
  end

  def revoke_all_tokens!
    transaction do
      increment!(:token_version)
      refresh_tokens.active.update_all(revoked_at: Time.current)
    end
  end

  def export_personal_data
    {
      account: {
        id: id,
        full_name: full_name,
        email: email,
        mobile: mobile,
        created_at: created_at
      },
      addresses: addresses.map { |a| a.slice(:id, :name, :phone, :address_line1, :address_line2, :city, :state, :pincode, :country, :address_type) },
      orders: orders.includes(:order_items).map do |o|
        {
          order_number: o.order_number,
          invoice_number: o.invoice_number,
          status: o.status,
          total_amount: o.total_amount.to_f,
          created_at: o.created_at,
          items: o.order_items.map { |i| { product_name: i.product_name, quantity: i.quantity, total_price: i.total_price.to_f } }
        }
      end,
      support_tickets: support_tickets.map { |t| t.slice(:ticket_number, :category, :subject, :status, :created_at) },
      notification_preferences: notification_preference&.slice(:in_app_enabled, :email_enabled, :push_enabled, :promotional_opt_in)
    }
  end

  OPEN_ORDER_STATUSES = %w[
    pending pending_payment confirmed processing packed ready_to_ship shipped in_transit out_for_delivery
    delivery_failed ndr_pending rto_initiated rto_in_transit return_requested return_approved
    refund_pending refund_initiated
  ].freeze
  OPEN_RETURN_STATUSES = %w[requested approved pickup_scheduled received inspected].freeze

  # Reasons the account cannot be deleted yet (empty when it is safe).
  def deletion_blockers
    blockers = []
    open_orders = orders.where(status: OPEN_ORDER_STATUSES).count
    blockers << "#{open_orders} order(s) are still in progress" if open_orders.positive?
    open_returns = return_requests.where(status: OPEN_RETURN_STATUSES).count
    blockers << "#{open_returns} return request(s) are still open" if open_returns.positive?
    open_refunds = Refund.where(order_id: orders.select(:id), status: %w[pending initiated]).count
    blockers << "#{open_refunds} refund(s) are still being processed" if open_refunds.positive?
    open_tickets = support_tickets.where.not(status: %w[resolved closed]).count
    blockers << "#{open_tickets} support ticket(s) are still open" if open_tickets.positive?
    blockers
  end

  def anonymize_and_deactivate!
    raise ActiveRecord::RecordNotDestroyed.new("Account has open orders, returns or refunds", self) if deletion_blockers.any?

    transaction do
      revoke_all_tokens!
      cart&.cart_items&.delete_all
      recently_viewed_products.delete_all
      abandoned_cart_events.update_all(status: "opted_out")

      if orders.exists?
        clear_personal_addresses!
        anon_email = "deleted_#{id}_#{SecureRandom.hex(4)}@anonymized.ceramicry.local"
        update_columns(
          full_name: "Deleted User",
          email: anon_email,
          mobile: nil,
          status: false,
          otp_pin: nil,
          reset_password_token: nil,
          deletion_requested_at: Time.current,
          anonymized_at: Time.current,
          deleted_at: Time.current
        )
      else
        # acts_as_paranoid only hides the row; an account that never ordered has no tax records, so erase it fully.
        destroy_fully!
      end
    end
  end

  private

  # Addresses printed on past orders/invoices must stay (tax records); every other saved address is removed.
  def clear_personal_addresses!
    used = Order.where(account_id: id).pluck(:shipping_address_id, :billing_address_id).flatten.compact.uniq
    all_addresses.where.not(id: used).destroy_all
  end

  def normalize_fields
    self.email = email.to_s.strip.downcase if email.present?
    self.full_name = full_name.to_s.strip.squeeze(" ") if full_name.present?
    self.mobile = mobile.to_s.strip if mobile.present?
  end

  def passwords_match
    return if password == password_confirmation

    errors.add(:password_confirmation, "doesn't match password")
  end

  def create_default_cart
    create_cart unless cart.present?
  end

  def create_default_notification_preference
    create_notification_preference unless notification_preference.present?
  end

  def send_account_created_email
    NotificationMailer.account_created(self).deliver_later
    send_email_verification! unless email_verified?
  end

  def send_password_updated_email
    NotificationMailer.password_updated(self).deliver_later
  end
end
