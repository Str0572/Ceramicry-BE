class PaymentReconciliation < ApplicationRecord
  STATUSES = %w[matched discrepancy resolved].freeze

  belongs_to :order
  belongs_to :payment_transaction, optional: true

  validates :reconciliation_date, presence: true
  validates :expected_amount, :gateway_amount, :gateway_fee, :settlement_amount, numericality: { greater_than_or_equal_to: 0 }
  validates :status, inclusion: { in: STATUSES }

  scope :recent, -> { order(reconciliation_date: :desc, created_at: :desc) }
end
