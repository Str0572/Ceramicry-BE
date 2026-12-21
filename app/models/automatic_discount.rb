class AutomaticDiscount < ApplicationRecord
  DISCOUNT_TYPES = %w[percentage fixed buy_x_get_y min_order].freeze
  SCOPE_TYPES = %w[all product category flash_sale].freeze

  validates :name, presence: true
  validates :discount_type, inclusion: { in: DISCOUNT_TYPES }
  validates :scope_type, inclusion: { in: SCOPE_TYPES }
  validates :discount_value, :min_order_amount, numericality: { greater_than_or_equal_to: 0 }

  attr_writer :target_product_ids, :target_category_ids

  after_commit :refresh_storefront_prices

  before_validation :assign_targets_from_scope
  validate :targets_present_for_scope

  # Admin form helpers: two pickers, the one matching the scope is stored in target_ids.
  def target_product_ids
    scope_type == "product" ? Array(target_ids) : []
  end

  def target_category_ids
    scope_type == "category" ? Array(target_ids) : []
  end

  scope :currently_active, -> {
    now = Time.current
    where(active: true)
      .where("starts_at IS NULL OR starts_at <= ?", now)
      .where("ends_at IS NULL OR ends_at >= ?", now)
      .order(priority: :asc, id: :asc)
  }

  def eligible_items_for(cart_items)
    items = Array(cart_items)
    case scope_type
    when "product"
      ids = target_ids.map(&:to_i)
      items.select { |i| ids.include?(i.product_id) }
    when "category"
      cat_ids = target_ids.map(&:to_i)
      items.select { |i| cat_ids.include?(i.product&.subcategory&.category_id) }
    else
      items
    end
  end

  def compute_discount_for(cart_items)
    items = Array(cart_items)
    return 0.to_d if items.empty?

    eligible_items = eligible_items_for(items)

    return 0.to_d if eligible_items.empty?

    eligible_subtotal = eligible_items.sum { |i| (i.variant&.price || 0).to_d * i.qty }
    return 0.to_d if eligible_subtotal < min_order_amount.to_d

    raw = case discount_type
    when "percentage"
            (eligible_subtotal * discount_value.to_d / 100.0).round(2)
    when "fixed", "min_order"
            [ discount_value.to_d, eligible_subtotal ].min
    when "buy_x_get_y"
            bx = [ buy_quantity.to_i, 1 ].max
            gy = [ get_quantity.to_i, 0 ].max
            if gy.zero?
              0.to_d
            else
              unit_prices = eligible_items.flat_map { |i| Array.new(i.qty, (i.variant&.price || 0).to_d) }.sort
              free_count = (unit_prices.size / (bx + gy)) * gy
              unit_prices.first(free_count).sum
            end
    else
            0.to_d
    end

    if max_discount_amount.present? && max_discount_amount.to_d > 0
      raw = [ raw, max_discount_amount.to_d ].min
    end

    [ raw, eligible_subtotal ].min.round(2)
  end

  private

  def refresh_storefront_prices
    SalePricing.clear_cache
    Rails.cache.write("catalog/version", Time.current.to_f)
  end

  def assign_targets_from_scope
    chosen = case scope_type
    when "product" then @target_product_ids.nil? ? target_ids : @target_product_ids
    when "category" then @target_category_ids.nil? ? target_ids : @target_category_ids
    else []
    end
    self.target_ids = Array(chosen).map(&:to_s).reject(&:blank?).map(&:to_i).select(&:positive?).uniq
  end

  def targets_present_for_scope
    return unless %w[product category].include?(scope_type)

    errors.add(:base, "Pick at least one #{scope_type} for this discount") if target_ids.blank?
  end
end
