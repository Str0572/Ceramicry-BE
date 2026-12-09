class InventoryReservation < ApplicationRecord
  STATUSES = %w[active confirmed released expired].freeze

  belongs_to :variant
  belongs_to :account
  belongs_to :order, optional: true

  validates :quantity, numericality: { only_integer: true, greater_than: 0 }
  validates :status, inclusion: { in: STATUSES }
  validates :expires_at, presence: true

  scope :active_unexpired, -> { where(status: "active").where("expires_at > ?", Time.current) }
  scope :expired_active, -> { where(status: "active").where("expires_at <= ?", Time.current) }
end
