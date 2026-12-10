class PaymentTransaction < ApplicationRecord
  STATUSES = %w[
    initiated
    pending
    authorized
    successful
    failed
    cancelled
    refund_pending
    partially_refunded
    refunded
  ].freeze

  belongs_to :order
  belongs_to :account
  has_many :refunds, dependent: :nullify
  has_many :payment_reconciliations, dependent: :nullify

  validates :transaction_number, presence: true, uniqueness: true
  validates :gateway, :payment_method, :currency, presence: true
  validates :amount, numericality: { greater_than_or_equal_to: 0 }
  validates :status, inclusion: { in: STATUSES }

  before_validation :assign_transaction_number, on: :create

  scope :recent, -> { order(created_at: :desc) }
  scope :successful, -> { where(status: %w[successful partially_refunded refunded]) }

  def refunded_total
    refunds.where(status: %w[initiated completed]).sum(:amount).to_d
  end

  def refundable_remaining
    return 0.to_d unless status.in?(%w[successful partially_refunded refund_pending])

    [ amount.to_d - refunded_total, 0.to_d ].max
  end

  private

  def assign_transaction_number
    self.transaction_number ||= "TXN#{Time.current.strftime('%Y%m%d')}#{SecureRandom.alphanumeric(6).upcase}"
  end
end
