class RtoInspection < ApplicationRecord
  STATUSES = %w[pending_verification verified].freeze
  DISPOSITIONS = %w[restock damaged missing incomplete].freeze

  belongs_to :order
  belongs_to :shiprocket_shipment, optional: true
  belongs_to :admin_user, optional: true

  validates :status, inclusion: { in: STATUSES }
  validates :order_id, uniqueness: { scope: :shiprocket_shipment_id }

  scope :pending, -> { where(status: "pending_verification") }
  scope :recent, -> { order(created_at: :desc) }
end
