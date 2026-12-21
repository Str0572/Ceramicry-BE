# Shows automatic (sale) discounts on product cards and product pages.
#
# The cart applies the same discounts on its own; this only mirrors the simple, per-unit kind
# (a plain percentage with no minimum order and no cap) so the storefront price matches what the
# customer will actually pay. Anything more complex is still applied in the cart.
module SalePricing
  Result = Struct.new(:price, :original_price, :percent, :name, keyword_init: true)

  CACHE_KEY = "sale_pricing/active".freeze

  def self.active_rules
    Rails.cache.fetch(CACHE_KEY, expires_in: 1.minute) do
      AutomaticDiscount.currently_active.filter_map do |d|
        next unless d.discount_type == "percentage"
        next if d.min_order_amount.to_d.positive? || d.max_discount_amount.to_d.positive?
        next unless d.discount_value.to_d.positive?

        { name: d.name, scope_type: d.scope_type, target_ids: Array(d.target_ids).map(&:to_i), percent: d.discount_value.to_d }
      end
    end
  end

  def self.clear_cache
    Rails.cache.delete(CACHE_KEY)
  end

  # Effective price for one variant, or nil when no sale applies.
  def self.for(variant)
    product = variant&.product
    return nil unless product && variant.price.to_d.positive?

    category_id = product.subcategory&.category_id
    rule = active_rules.select { |r| applies?(r, product.id, category_id) }.max_by { |r| r[:percent] }
    return nil unless rule

    base = variant.price.to_d
    sale = (base * (100 - [ rule[:percent], 100.to_d ].min) / 100).round(2)
    original = [ variant.original_price.to_d, base ].max
    Result.new(price: sale, original_price: original, percent: ((original - sale) / original * 100).round, name: rule[:name])
  end

  def self.applies?(rule, product_id, category_id)
    case rule[:scope_type]
    when "product" then rule[:target_ids].include?(product_id)
    when "category" then category_id && rule[:target_ids].include?(category_id)
    else true
    end
  end
end
