class Refund < ApplicationRecord
  STATUSES = %w[pending initiated completed failed].freeze

  belongs_to :order
  belongs_to :payment_transaction, optional: true
  belongs_to :return_request, optional: true
  belongs_to :processed_by, class_name: "AdminUser", optional: true
  has_one :credit_note, dependent: :nullify

  validates :refund_number, presence: true, uniqueness: true
  validates :amount, numericality: { greater_than: 0 }
  validates :reason, presence: true
  validates :status, inclusion: { in: STATUSES }

  before_validation :assign_refund_number, on: :create

  scope :recent, -> { order(created_at: :desc) }

  private

  def assign_refund_number
    self.refund_number ||= "RFD#{Time.current.strftime('%Y%m%d')}#{SecureRandom.alphanumeric(5).upcase}"
  end
end
