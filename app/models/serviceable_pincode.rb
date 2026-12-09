class ServiceablePincode < ApplicationRecord
  validates :pincode, presence: true, uniqueness: true, format: { with: /\A[0-9]{6}\z/, message: "must be a 6-digit Indian pincode" }
  validates :min_delivery_days, :max_delivery_days, numericality: { only_integer: true, greater_than: 0, less_than_or_equal_to: 30 }
  validate :max_days_gte_min_days

  scope :serviceable, -> { where(serviceable: true) }

  private

  def max_days_gte_min_days
    return if min_delivery_days.nil? || max_delivery_days.nil?
    errors.add(:max_delivery_days, "must be greater than or equal to min delivery days") if max_delivery_days < min_delivery_days
  end
end
