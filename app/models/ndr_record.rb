class NdrRecord < ApplicationRecord
  STATUSES = %w[open action_submitted reattempt_scheduled resolved rto_initiated failed].freeze
  ACTIONS = %w[re-attempt return].freeze

  belongs_to :order
  belongs_to :shiprocket_shipment
  belongs_to :submitted_by, class_name: "AdminUser", optional: true

  validates :ndr_reason, :reported_at, presence: true
  validates :status, inclusion: { in: STATUSES }
  validates :attempt_number, numericality: { only_integer: true, greater_than: 0 }

  scope :recent, -> { order(reported_at: :desc, id: :desc) }
  scope :open_cases, -> { where(status: %w[open action_submitted reattempt_scheduled]) }
end
