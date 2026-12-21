# Compact product payload for listings, search, cart suggestions and recommendations.
class ProductCardSerializer < ActiveModel::Serializer
  attributes :id, :name, :slug, :material, :brand, :is_featured, :is_new, :average_rating, :review_count,
             :price, :original_price, :discount_percentage, :in_stock, :default_variant_id, :image,
             :category, :subcategory

  def average_rating
    object.rating_average.to_f
  end

  def review_count
    object.reviews_count.to_i
  end

  def price
    (sale&.price || primary_variant&.price)&.to_f
  end

  def original_price
    (sale&.original_price || primary_variant&.original_price)&.to_f
  end

  def discount_percentage
    sale ? sale.percent : primary_variant&.discount_percentage.to_i
  end

  def in_stock
    live_variants.any? { |v| v.available_quantity.positive? }
  end

  def default_variant_id
    primary_variant&.id
  end

  def image
    variant = ([ primary_variant ] + live_variants).compact.find { |v| v.product_images.attached? }
    variant ? ImageUrl.for(variant.product_images.first, width: 600) : nil
  end

  def category
    cat = object.subcategory&.category
    cat ? { name: cat.name, slug: cat.slug } : nil
  end

  def subcategory
    sub = object.subcategory
    sub ? { name: sub.name, slug: sub.slug } : nil
  end

  private

  def sale
    return @sale if defined?(@sale)

    @sale = primary_variant && SalePricing.for(primary_variant)
  end

  def live_variants
    @live_variants ||= object.variants.reject(&:deleted?)
  end

  # Cheapest in-stock variant, or the cheapest variant if everything is sold out.
  def primary_variant
    @primary_variant ||= live_variants.select { |v| v.available_quantity.positive? }.min_by(&:price) || live_variants.min_by(&:price)
  end
end
