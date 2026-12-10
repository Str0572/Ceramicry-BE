class SupportTicket < ApplicationRecord
  CATEGORIES = %w[
    order_issue
    payment_issue
    delivery_issue
    cancellation
    return_refund
    product_issue
    damaged_product
    account_issue
    general_inquiry
  ].freeze

  STATUSES = %w[
    open
    in_progress
    waiting_for_customer
    waiting_for_support
    resolved
    closed
  ].freeze

  PRIORITIES = %w[low normal high urgent].freeze

  belongs_to :account
  belongs_to :order, optional: true
  belongs_to :assigned_admin, class_name: "AdminUser", optional: true
  has_many :messages, class_name: "SupportTicketMessage", dependent: :destroy
  has_many_attached :attachments

  validates :ticket_number, presence: true, uniqueness: true
  validates :category, presence: true, inclusion: { in: CATEGORIES }
  validates :status, presence: true, inclusion: { in: STATUSES }
  validates :priority, presence: true, inclusion: { in: PRIORITIES }
  validates :subject, presence: true, length: { minimum: 3, maximum: 180 }
  validates :description, presence: true, length: { minimum: 5, maximum: 5000 }
  validate :validate_attachments

  before_validation :assign_ticket_number, on: :create
  after_create_commit :notify_ticket_created

  scope :recent, -> { order(created_at: :desc) }

  def to_param
    ticket_number
  end

  def public_messages
    messages.where(internal_note: false).order(created_at: :asc)
  end

  def can_reopen?
    status == "resolved"
  end

  def response_time_minutes
    return nil unless first_responded_at

    ((first_responded_at - created_at) / 60.0).round(1)
  end

  def resolution_time_minutes
    return nil unless resolved_at

    ((resolved_at - created_at) / 60.0).round(1)
  end

  def reopen!(actor:, reason: nil)
    return false unless can_reopen?

    transaction do
      update!(status: "open", resolved_at: nil, reopened_count: reopened_count + 1)
      if reason.present?
        messages.create!(sender: actor, body: "Ticket reopened: #{reason}", internal_note: false)
      end
    end
    NotificationService.notify(
      account: account,
      event_type: "support_ticket_updated",
      title: "Support Ticket ##{ticket_number} Reopened",
      message: "Your support ticket '#{subject}' has been reopened.",
      notifiable: self,
      action_url: "/support/#{ticket_number}"
    )
    true
  end

  def transition_status!(new_status, admin: nil)
    return false unless STATUSES.include?(new_status)
    return true if status == new_status

    attrs = { status: new_status }
    attrs[:resolved_at] = Time.current if new_status == "resolved"
    attrs[:closed_at] = Time.current if new_status == "closed"
    attrs[:assigned_admin_id] = admin.id if admin && assigned_admin_id.nil?

    update!(attrs)

    event = case new_status
    when "resolved" then "support_ticket_resolved"
    when "closed" then "support_ticket_closed"
    else "support_ticket_updated"
    end

    NotificationService.notify(
      account: account,
      event_type: event,
      title: "Ticket ##{ticket_number} - #{new_status.humanize}",
      message: "Your support ticket '#{subject}' status changed to #{new_status.humanize}.",
      notifiable: self,
      action_url: "/support/#{ticket_number}"
    )
    true
  end

  private

  def assign_ticket_number
    self.ticket_number ||= "TKT#{Time.current.strftime('%Y%m%d')}#{SecureRandom.alphanumeric(4).upcase}"
  end

  def validate_attachments
    return unless attachments.attached?

    max_size = ENV.fetch("MAX_UPLOAD_SIZE_MB", 5).to_i.megabytes
    allowed_types = %w[image/jpeg image/png image/webp application/pdf]
    attachments.each do |file|
      errors.add(:attachments, "exceeds #{max_size / 1.megabyte}MB limit") if file.blob.byte_size > max_size
      errors.add(:attachments, "must be JPEG, PNG, WEBP, or PDF") unless allowed_types.include?(file.blob.content_type)
    end
  end

  def notify_ticket_created
    NotificationService.notify(
      account: account,
      event_type: "support_ticket_created",
      title: "Support Ticket ##{ticket_number} Created",
      message: "We have received your support request: #{subject}. Our team will respond shortly.",
      notifiable: self,
      action_url: "/support/#{ticket_number}",
      idempotency_key: "ticket_created_#{id}"
    )
    AlertService.notify(
      title: "New Support Ticket ##{ticket_number}",
      message: "Customer #{account&.full_name.presence || account&.email}: #{subject}",
      severity: "info",
      context: { ticket_number: ticket_number, priority: priority }
    )
  end
end
