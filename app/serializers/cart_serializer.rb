class CartSerializer < ActiveModel::Serializer
  attributes :id, :total_items, :subtotal, :coupon, :pricing
  has_many :cart_items, serializer: CartItemSerializer

  def total_items
    object.cart_items.sum(&:qty)
  end

  def subtotal
    object.cart_items.sum { |i| i.variant&.price.to_d * i.qty }.round(2).to_f
  end

  def coupon
    instance_options[:coupon]
  end

  def pricing
    instance_options[:pricing]
  end
end
