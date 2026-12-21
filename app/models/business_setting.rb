class BusinessSetting < ApplicationRecord
  # These ids end up inside scripts on every page, so only the exact public formats are accepted.
  validates :gtm_container_id, format: { with: /\AGTM-[A-Z0-9]{4,10}\z/, message: "must look like GTM-XXXXXXX" }, allow_blank: true
  validates :ga4_measurement_id, format: { with: /\AG-[A-Z0-9]{6,12}\z/, message: "must look like G-XXXXXXXXXX" }, allow_blank: true
  validates :meta_pixel_id, format: { with: /\A[0-9]{8,20}\z/, message: "must be the numeric Pixel ID (8 to 20 digits)" }, allow_blank: true
  validates :business_name, :legal_name, :state, :support_email, :invoice_prefix, :credit_note_prefix, presence: true
  # "PREFIX/2627/00001" must stay within the 16-character limit of Rule 46 of the CGST Rules.
  validates :invoice_prefix, :credit_note_prefix, length: { maximum: 5 }, format: { with: %r{\A[A-Z0-9\-]+\z}, message: "may only use capital letters, digits and hyphens" }
  validate :state_must_be_known
  validate :gstin_must_be_valid, if: -> { gstin.present? }

  after_commit -> { Rails.cache.delete("business_settings/public_config") }
  validates :free_shipping_threshold, :default_shipping_fee, numericality: { greater_than_or_equal_to: 0 }
  validates :default_processing_days, numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than_or_equal_to: 30 }
  validates :dispatch_cutoff_hour, numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than_or_equal_to: 23 }
  validates :abandoned_cart_hours, numericality: { only_integer: true, greater_than_or_equal_to: 1, less_than_or_equal_to: 168 }
  validates :shiprocket_default_weight, :shiprocket_default_length, :shiprocket_default_breadth, :shiprocket_default_height,
            numericality: { greater_than: 0 }

  def self.current
    first_or_create!(
      business_name: "Ceramicry",
      legal_name: "Ceramicry Studio",
      state: "Delhi",
      pincode: "110053",
      support_email: ENV.fetch("MAILER_FROM", "ceramicry@gmail.com"),
      support_phone: "+91 99900-21009",
      address: "H-105, Street No 13, Jai Prakash Nagar, Ghonda, Delhi-110053",
      free_shipping_threshold: 10_000.0,
      default_shipping_fee: 199.0
    )
  end

  def allocate_invoice_number!
    with_lock do
      seq = next_invoice_sequence
      fy = current_financial_year_code
      code = "#{invoice_prefix}/#{fy}/#{seq.to_s.rjust(5, '0')}"
      update!(next_invoice_sequence: seq + 1)
      code
    end
  end

  def allocate_credit_note_number!
    with_lock do
      seq = next_credit_note_sequence
      fy = current_financial_year_code
      code = "#{credit_note_prefix}/#{fy}/#{seq.to_s.rjust(5, '0')}"
      update!(next_credit_note_sequence: seq + 1)
      code
    end
  end

  def effective_pickup_location
    shiprocket_pickup_location.presence || ENV["SHIPROCKET_PICKUP_LOCATION"].presence || "warehouse"
  end

  def public_config
    Rails.cache.fetch("business_settings/public_config", expires_in: 10.minutes) { build_public_config }
  end

  def build_public_config
    {
      business_name: business_name,
      support_email: support_email,
      support_phone: support_phone,
      free_shipping_threshold: free_shipping_threshold.to_f,
      default_shipping_fee: default_shipping_fee.to_f,
      ga4_measurement_id: ga4_measurement_id,
      meta_pixel_id: meta_pixel_id,
      google_ads_id: google_ads_id,
      gtm_container_id: gtm_container_id,
      legal_name: legal_name,
      address: address,
      gstin: gstin,
      grievance_officer_name: grievance_officer_name,
      grievance_officer_email: grievance_officer_email
    }
  end

  private

  def state_must_be_known
    errors.add(:state, "is not a recognised Indian state or union territory") if GstStateCodes.code_for(state).blank?
  end

  def gstin_must_be_valid
    errors.add(:gstin, "is not a valid GSTIN") unless GstStateCodes.valid_gstin?(gstin)
  end

  def current_financial_year_code
    now = Time.current.in_time_zone("Asia/Kolkata")
    start_year = now.month >= 4 ? now.year : now.year - 1
    "#{start_year.to_s[-2..]}#{(start_year + 1).to_s[-2..]}"
  end
end
