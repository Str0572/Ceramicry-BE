class CodCollection < ApplicationRecord
  STATUSES = %w[pending collected remitted disputed cancelled].freeze
  REMITTANCE_STATUSES = %w[pending in_transit settled disputed cancelled].freeze

  belongs_to :order

  validates :order_id, uniqueness: true
  validates :expected_amount, :collected_amount, :remitted_amount, numericality: { greater_than_or_equal_to: 0 }
  validates :status, inclusion: { in: STATUSES }

  after_commit :notify_disputed_remittance, if: :saved_change_to_status?

  scope :recent, -> { order(created_at: :desc) }
  scope :outstanding, -> { where(status: %w[pending collected]) }

  def outstanding_amount
    return 0.to_d if status == "cancelled"

    [ expected_amount.to_d - collected_amount.to_d, 0.to_d ].max
  end

  private

  def notify_disputed_remittance
    return unless status == "disputed"

    AlertService.notify(
      title: "COD Remittance Disputed for Order ##{order&.order_number}",
      message: "COD collection for order ##{order&.order_number} (Expected: ₹#{expected_amount}) was marked disputed.",
      severity: "critical",
      context: { order_number: order&.order_number, expected_amount: expected_amount.to_f }
    )
  end
end
