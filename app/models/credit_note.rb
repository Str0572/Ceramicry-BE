class CreditNote < ApplicationRecord
  belongs_to :order
  belongs_to :return_request, optional: true
  belongs_to :refund, optional: true

  validates :credit_note_number, presence: true, uniqueness: true
  validates :reason, :issued_at, presence: true

  before_validation :assign_defaults, on: :create

  scope :recent, -> { order(issued_at: :desc) }

  before_update { raise ActiveRecord::ReadOnlyRecord, "CreditNote records are immutable" }
  before_destroy { raise ActiveRecord::ReadOnlyRecord, "CreditNote records cannot be deleted" }

  private

  def assign_defaults
    self.issued_at ||= Time.current
    self.credit_note_number ||= BusinessSetting.current.allocate_credit_note_number!
    self.original_invoice_number ||= order&.invoice_number
  end
end
