class VariantSerializer < ActiveModel::Serializer
  include Rails.application.routes.url_helpers
  attributes :id, :sku, :barcode, :size, :color, :price, :original_price, :discount_percentage,
             :stock_quantity, :available_quantity, :stock_status, :product_id, :product_images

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

    object.product_images.map do |img|
      Rails.application.routes.url_helpers.rails_blob_url(img, only_path: false)
    end
  end
end
