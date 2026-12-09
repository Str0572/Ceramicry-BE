class Notification < ApplicationRecord
  belongs_to :account
  belongs_to :notifiable, polymorphic: true, optional: true
  has_many :delivery_logs, class_name: "NotificationDeliveryLog", dependent: :nullify

  validates :event_type, :title, :message, presence: true

  scope :unread, -> { where(read_at: nil) }
  scope :recent, -> { order(created_at: :desc) }

  def read?
    read_at.present?
  end

  def mark_read!
    update!(read_at: Time.current) unless read?
  end
end
