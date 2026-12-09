class Address < ApplicationRecord
  belongs_to :account
  has_many :shipping_orders, class_name: "Order", foreign_key: :shipping_address_id, dependent: :nullify
  has_many :billing_orders, class_name: "Order", foreign_key: :billing_address_id, dependent: :nullify

  before_validation :normalize_fields

  validates :name, :phone, :address_line1, :city, :state, :pincode, :country, presence: true
  validates :name, length: { minimum: 2, maximum: 100 }
  validates :address_line1, length: { minimum: 5, maximum: 250 }
  validates :pincode, format: { with: /\A[0-9]{6}\z/, message: "must be a valid 6-digit pincode" }
  validates :phone, format: { with: /\A[+]?[0-9]{10,15}\z/, message: "must be a valid 10 to 15 digit phone number" }
  validates :address_type, inclusion: { in: %w[home work other] }

  enum :address_type, { home: 0, work: 1, other: 2 }

  scope :default, -> { where(is_default: true) }

  before_save :set_single_default

  def full_address
    [address_line1, address_line2, city, state, pincode, country].compact_blank.join(", ")
  end

  private

  def normalize_fields
    self.name = name.to_s.strip if name.present?
    self.phone = phone.to_s.gsub(/\s+|-/, "") if phone.present?
    self.pincode = pincode.to_s.strip if pincode.present?
    self.city = city.to_s.strip if city.present?
    self.state = state.to_s.strip if state.present?
    self.country = country.to_s.strip.presence || "India"
  end

  def set_single_default
    if is_default_changed? && is_default?
      Address.where(account_id: account_id).where.not(id: id).update_all(is_default: false)
    end
  end
end
