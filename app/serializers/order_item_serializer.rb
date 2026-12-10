class OrderItemSerializer < ActiveModel::Serializer
  attributes :id, :quantity, :cancelled_quantity, :returned_quantity, :active_quantity, :returnable_quantity,
             :status, :hsn_code, :tax_rate, :tax_inclusive, :unit_price, :total_price, :discount_amount,
             :taxable_value, :tax_amount, :cgst_amount, :sgst_amount, :igst_amount, :paid_amount,
             :product_name, :variant_details, :product_name_with_variant, :product_slug, :variant_id, :image

  def active_quantity
    object.active_quantity
  end

  def returnable_quantity
    object.returnable_quantity
  end

  def product_name_with_variant
    object.product_name_with_variant
  end

  def product_slug
    object.product&.slug
  end

  def image
    img = object.variant&.product_images&.first
    img ? ImageUrl.for(img, width: 200) : nil
  end
end
