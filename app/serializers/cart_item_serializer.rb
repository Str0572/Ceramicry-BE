class CartItemSerializer < ActiveModel::Serializer
  attributes :id, :qty, :variant_id, :unit_price, :line_total, :available, :product, :variant

  # Always the live price: a price change in admin shows up in the cart immediately.
  def unit_price
    object.variant&.price.to_f
  end

  def line_total
    (object.variant&.price.to_d * object.qty).round(2).to_f
  end

  def available
    v = object.variant
    p = object.product
    v.present? && !v.deleted? && p&.active? && !p.deleted? && v.available_quantity >= object.qty
  end

  def product
    p = object.product
    return nil unless p

    img = object.variant&.product_images&.first || p.variants.find { |v| v.product_images.attached? }&.product_images&.first
    { id: p.id, name: p.name, slug: p.slug, material: p.material, tax_rate: p.tax_rate.to_f,
      tax_inclusive: p.tax_inclusive, image: img ? ImageUrl.for(img, width: 300) : nil }
  end

  def variant
    v = object.variant
    return nil unless v

    { id: v.id, sku: v.sku, size: v.size, color: v.color, price: v.price.to_f, original_price: v.original_price&.to_f,
      available_quantity: v.available_quantity, stock_status: v.stock_status }
  end
end
