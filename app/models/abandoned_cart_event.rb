class AbandonedCartEvent < ApplicationRecord
  STATUSES = %w[detected reminded recovered expired opted_out].freeze

  belongs_to :cart
  belongs_to :account
  belongs_to :recovered_order, class_name: "Order", optional: true

  validates :recovery_token, presence: true, uniqueness: true
  validates :status, inclusion: { in: STATUSES }

  before_validation :assign_recovery_token, on: :create

  scope :recent, -> { order(created_at: :desc) }

  private

  def assign_recovery_token
    self.recovery_token ||= SecureRandom.urlsafe_base64(24)
  end
end
