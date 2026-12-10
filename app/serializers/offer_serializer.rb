class OfferSerializer < ActiveModel::Serializer
  attributes :code, :discount, :discount_type, :min_order, :max_discount_amount, :description, :expires_at, :first_order_only
end
