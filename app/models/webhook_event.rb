class WebhookEvent < ApplicationRecord
  STATUSES = %w[received processed failed ignored].freeze

  validates :provider, :event_key, presence: true
  validates :event_key, uniqueness: { scope: :provider }
  validates :status, inclusion: { in: STATUSES }

  scope :recent, -> { order(created_at: :desc) }
end
