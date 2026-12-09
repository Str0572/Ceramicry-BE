class OrderItemSerializer < ActiveModel::Serializer
  attributes :id, :quantity, :cancelled_quantity, :returned_quantity, :active_quantity, :returnable_quantity,
             :status, :hsn_code, :tax_rate, :tax_amount, :cgst_amount, :sgst_amount, :igst_amount,
             :tax_inclusive, :unit_price, :total_price, :product_name, :variant_details,
             :product_name_with_variant, :created_at, :updated_at

  belongs_to :product, serializer: ProductSerializer
  belongs_to :variant, serializer: VariantSerializer

  def active_quantity
    object.active_quantity
  end

  def returnable_quantity
    object.returnable_quantity
  end

  def product_name_with_variant
    object.product_name_with_variant
  end
end
