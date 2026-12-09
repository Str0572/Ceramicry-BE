class NotificationDeliveryLog < ApplicationRecord
  CHANNELS = %w[in_app email push].freeze
  STATUSES = %w[queued sent failed skipped].freeze

  belongs_to :notification, optional: true
  belongs_to :account, optional: true

  validates :channel, presence: true, inclusion: { in: CHANNELS }
  validates :status, presence: true, inclusion: { in: STATUSES }
  validates :event_type, presence: true
end
