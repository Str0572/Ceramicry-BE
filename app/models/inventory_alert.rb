class InventoryAlert < ApplicationRecord
  ALERT_TYPES = %w[low_stock out_of_stock critical_stock unusual_change].freeze
  STATUSES = %w[open acknowledged resolved].freeze

  belongs_to :variant

  validates :alert_type, presence: true, inclusion: { in: ALERT_TYPES }
  validates :status, presence: true, inclusion: { in: STATUSES }
  validates :message, presence: true

  scope :open_alerts, -> { where(status: "open").order(created_at: :desc) }

  def resolve!
    update!(status: "resolved", resolved_at: Time.current) unless status == "resolved"
  end
end
