class ContactMessage < ApplicationRecord
  INQUIRY_TYPES = %w[general product order wholesale return custom].freeze
  STATUSES = %w[new in_progress resolved].freeze

  before_validation :normalize_fields
  after_create_commit :email_to_owner

  validates :name, presence: true, length: { minimum: 2, maximum: 100 }
  validates :email, presence: true, format: { with: URI::MailTo::EMAIL_REGEXP }
  validates :phone, format: { with: /\A[+]?[0-9]{10,15}\z/, message: "must be a valid 10 to 15 digit phone number" }, allow_blank: true
  validates :inquiry_type, inclusion: { in: INQUIRY_TYPES }
  validates :subject, presence: true, length: { minimum: 3, maximum: 150 }
  validates :message, presence: true, length: { minimum: 10, maximum: 3000 }
  validates :status, inclusion: { in: STATUSES }

  private

  # Every enquiry is saved here AND mailed to the owner, who answers it from the mailbox.
  def email_to_owner
    NotificationMailer.contact_message_received(self).deliver_later
    NotificationMailer.generic_notification(
      email, "We Have Received Your Enquiry - #{subject}".truncate(120),
      "Dear #{name}, thank you for contacting us. We have received your enquiry regarding \"#{subject}\" and our team will respond to you by email shortly."
    ).deliver_later
  rescue StandardError => e
    Rails.logger.error("[ContactMessage] owner email failed for ##{id}: #{e.message}")
  end

  def normalize_fields
    self.name = name.to_s.strip if name.present?
    self.email = email.to_s.strip.downcase if email.present?
    self.phone = phone.to_s.gsub(/[\s-]/, "").presence
    self.subject = subject.to_s.strip if subject.present?
    self.message = message.to_s.strip if message.present?
    self.inquiry_type = inquiry_type.to_s.strip.downcase.presence || "general"
  end
end
