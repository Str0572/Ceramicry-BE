class Offer < ApplicationRecord
  has_many :offer_usages, dependent: :destroy
  has_many :accounts, through: :offer_usages
  has_many :orders, dependent: :nullify
  has_many :marketing_campaigns, dependent: :nullify

  before_validation -> { self.code = code.to_s.strip.upcase if code.present? }
  before_validation :clean_scope_ids

  # Admin form helper: account ids typed as "12, 15, 20".
  def eligible_account_ids_csv
    Array(eligible_account_ids).join(", ")
  end

  def eligible_account_ids_csv=(value)
    self.eligible_account_ids = value.to_s.split(/[\s,]+/).map(&:to_i).select(&:positive?).uniq
  end

  validates :code, presence: true, uniqueness: { case_sensitive: false }
  validates :discount, presence: true, numericality: { greater_than_or_equal_to: 0 }
  validates :min_order, numericality: { greater_than_or_equal_to: 0 }
  validates :max_discount_amount, numericality: { greater_than: 0 }, allow_nil: true
  validates :usage_limit, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :per_customer_limit, numericality: { only_integer: true, greater_than: 0 }

  enum :discount_type, { percentage: "percentage", fixed: "fixed" }

  scope :active, -> {
    now = Time.current
    where(active: true)
      .where("starts_at IS NULL OR starts_at <= ?", now)
      .where("expires_at IS NULL OR expires_at > ?", now)
  }

  after_create_commit :enqueue_offer_broadcast

  def valid_for?(account, subtotal, cart_items: nil)
    return false unless active?
    return false if not_started? || expired?
    return false if usage_exceeded?
    return false if account && customer_limit_exceeded?(account)
    return false if first_order_only? && account && account.orders.where.not(status: %w[cancelled payment_failed]).exists?
    return false if eligible_account_ids.present? && account && !eligible_account_ids.map(&:to_i).include?(account.id)

    applicable_subtotal = applicable_subtotal_for(subtotal, cart_items)
    return false if applicable_subtotal <= 0 && cart_items.present?
    return false if subtotal.to_d < min_order.to_d

    true
  end

  def not_started?
    starts_at.present? && Time.current < starts_at
  end

  def expired?
    expires_at.present? && Time.current > expires_at
  end

  scope :publicly_listed, -> { where(is_public: true) }

  def usage_exceeded?
    usage_limit.positive? && offer_usages_count.to_i >= usage_limit
  end

  # A customer may see an offer if it is public or targeted at them.
  def visible_to?(account)
    return true if is_public? && eligible_account_ids.blank?

    account.present? && eligible_account_ids.map(&:to_i).include?(account.id)
  end

  def customer_limit_exceeded?(account)
    limit = [ per_customer_limit.to_i, 1 ].max
    offer_usages.where(account_id: account.id).count >= limit
  end

  def applicable_subtotal_for(total_subtotal, cart_items = nil)
    return total_subtotal.to_d if cart_items.blank? || (applicable_product_ids.blank? && applicable_category_ids.blank?)

    prod_ids = Array(applicable_product_ids).map(&:to_i)
    cat_ids = Array(applicable_category_ids).map(&:to_i)

    matched = Array(cart_items).select do |item|
      (prod_ids.any? && prod_ids.include?(item.product_id)) ||
        (cat_ids.any? && cat_ids.include?(item.product&.subcategory&.category_id))
    end
    matched.sum { |item| (item.variant&.price || 0).to_d * item.qty }
  end

  def apply_discount(amount, cart_items: nil)
    eligible_base = applicable_subtotal_for(amount, cart_items)
    raw = case discount_type
    when "percentage"
            (eligible_base * (discount.to_d / 100.0)).round(2)
    when "fixed"
            [ discount.to_d, eligible_base ].min
    else
            0.to_d
    end

    if max_discount_amount.present? && max_discount_amount.to_d > 0
      raw = [ raw, max_discount_amount.to_d ].min
    end

    [ raw, amount.to_d ].min.round(2)
  end

  def self.available_for_account(account, subtotal = 0, cart_items: nil)
    active.order(created_at: :desc).select do |o|
      o.visible_to?(account) && o.valid_for?(account, subtotal, cart_items: cart_items)
    end
  end

  # Why a code cannot be used right now (nil when it can).
  def rejection_reason(account, subtotal, cart_items: nil)
    return "Coupon has not started yet" if not_started?
    return "Coupon expired" if expired?
    return "Coupon is not active" unless active?
    return "Offer usage limit reached" if usage_exceeded?
    return "You have reached the usage limit for this coupon" if account && customer_limit_exceeded?(account)
    return "This coupon is valid for first orders only" if first_order_only? && account && account.orders.where.not(status: %w[cancelled payment_failed]).exists?
    return "This coupon is not available for your account" if eligible_account_ids.present? && !(account && eligible_account_ids.map(&:to_i).include?(account.id))
    return "Minimum order of \u20B9#{min_order.to_d.round(0)} required" if subtotal.to_d < min_order.to_d
    return "This coupon is not applicable to items in your cart" unless valid_for?(account, subtotal, cart_items: cart_items)

    nil
  end

  private

  # Multi-selects submit a blank entry; "[\"\"]" is not empty, so it would silently match nothing.
  def clean_scope_ids
    %i[applicable_product_ids applicable_category_ids eligible_account_ids].each do |attr|
      self[attr] = Array(self[attr]).map(&:to_s).reject(&:blank?).map(&:to_i).select(&:positive?).uniq
    end
  end

  def enqueue_offer_broadcast
    OfferBroadcastJob.perform_later(id)
  end
end
