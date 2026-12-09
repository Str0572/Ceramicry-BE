class CodCollection < ApplicationRecord
  STATUSES = %w[pending collected remitted disputed cancelled].freeze
  REMITTANCE_STATUSES = %w[pending in_transit settled disputed cancelled].freeze

  belongs_to :order

  validates :order_id, uniqueness: true
  validates :expected_amount, :collected_amount, :remitted_amount, numericality: { greater_than_or_equal_to: 0 }
  validates :status, inclusion: { in: STATUSES }

  scope :recent, -> { order(created_at: :desc) }
  scope :outstanding, -> { where(status: %w[pending collected]) }

  def outstanding_amount
    return 0.to_d if status == "cancelled"

    [expected_amount.to_d - collected_amount.to_d, 0.to_d].max
  end
end
