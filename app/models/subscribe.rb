class Subscribe < ApplicationRecord
  EMAIL_REGEX = /\A[\w+\-.]+@[a-z\d\-.]+\.[a-z]+\z/i

  validates :email, presence: true, uniqueness: { case_sensitive: false }, format: { with: EMAIL_REGEX }

  before_validation { self.email = email.to_s.strip.downcase }
  before_create :assign_tokens

  scope :confirmed, -> { where.not(confirmed_at: nil).where(unsubscribed_at: nil) }

  def confirmed?
    confirmed_at.present? && unsubscribed_at.nil?
  end

  def send_confirmation!
    update_columns(confirmation_token: SecureRandom.urlsafe_base64(24), confirmation_sent_at: Time.current) if confirmation_token.blank?
    NotificationMailer.newsletter_confirmation(self).deliver_later
  end

  private

  def assign_tokens
    self.confirmation_token ||= SecureRandom.urlsafe_base64(24)
    self.unsubscribe_token ||= SecureRandom.urlsafe_base64(24)
    self.confirmation_sent_at ||= Time.current
  end
end
