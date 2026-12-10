class Address < ApplicationRecord
  belongs_to :account
  has_many :shipping_orders, class_name: "Order", foreign_key: :shipping_address_id, dependent: :restrict_with_error
  has_many :billing_orders, class_name: "Order", foreign_key: :billing_address_id, dependent: :restrict_with_error

  before_validation :normalize_fields

  validates :name, :phone, :address_line1, :city, :state, :pincode, :country, presence: true
  validates :name, length: { minimum: 2, maximum: 100 }
  validates :address_line1, length: { minimum: 5, maximum: 250 }
  validates :pincode, format: { with: /\A[0-9]{6}\z/, message: "must be a valid 6-digit pincode" }
  validates :phone, format: { with: /\A[+]?[0-9]{10,15}\z/, message: "must be a valid 10 to 15 digit phone number" }
  validates :address_type, inclusion: { in: %w[home work other] }
  validates :company_name, length: { maximum: 150 }, allow_blank: true
  validate :state_must_be_known, if: -> { country.to_s.casecmp?("India") }
  validate :gstin_must_be_valid, if: -> { gstin.present? }

  enum :address_type, { home: 0, work: 1, other: 2 }

  scope :default, -> { where(is_default: true) }

  before_save :set_single_default

  def used_by_orders?
    Order.where("shipping_address_id = :id OR billing_address_id = :id", id: id).exists?
  end

  # Addresses on past orders are archived (hidden) instead of deleted, so invoices keep their address.
  def remove!
    if used_by_orders?
      update_columns(archived_at: Time.current, is_default: false)
    else
      destroy!
    end
  end

  def b2b?
    gstin.present?
  end

  def full_address
    [ address_line1, address_line2, city, state, pincode, country ].compact_blank.join(", ")
  end

  private

  def normalize_fields
    self.name = name.to_s.strip if name.present?
    self.phone = phone.to_s.gsub(/\s+|-/, "") if phone.present?
    self.pincode = pincode.to_s.strip if pincode.present?
    self.city = city.to_s.strip if city.present?
    self.state = state.to_s.strip if state.present?
    self.country = country.to_s.strip.presence || "India"
    self.gstin = gstin.to_s.strip.upcase.presence
    self.company_name = company_name.to_s.strip.presence
    if state.present?
      self.state_code = GstStateCodes.code_for(state)
      canonical = GstStateCodes.name_for(state_code)
      self.state = canonical if canonical
    end
  end

  def state_must_be_known
    errors.add(:state, "is not a recognised Indian state or union territory") if state.present? && state_code.blank?
  end

  def gstin_must_be_valid
    unless GstStateCodes.valid_gstin?(gstin)
      errors.add(:gstin, "is not a valid GSTIN")
      return
    end
    if state_code.present? && gstin[0, 2] != state_code
      errors.add(:gstin, "state code (#{gstin[0, 2]}) does not match the billing state #{state}")
    end
  end

  def set_single_default
    if is_default_changed? && is_default?
      Address.where(account_id: account_id).where.not(id: id).update_all(is_default: false)
    end
  end
end
