class VariantSerializer < ActiveModel::Serializer
  attributes :id, :sku, :barcode, :size, :color, :price, :original_price, :discount_percentage,
             :stock_quantity, :available_quantity, :stock_status, :product_id, :product_images, :product_image_thumbnails

  def stock_quantity
    object.available_quantity
  end

  def available_quantity
    object.available_quantity
  end

  def stock_status
    object.stock_status
  end

  def product_images
    return [] unless object.product_images.attached?

    object.product_images.map { |img| ImageUrl.for(img, width: 1200) }
  end

  def product_image_thumbnails
    return [] unless object.product_images.attached?

    object.product_images.map { |img| ImageUrl.for(img, width: 160) }
  end
end
