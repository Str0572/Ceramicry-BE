class OfferSerializer < ActiveModel::Serializer
  attributes :id, :code, :discount, :discount_type, :min_order, :description, :active, :expires_at, :usage_limit, :remaining_uses

  def remaining_uses
    return nil if object.usage_limit.zero?

    used = object.offer_usages.loaded? ? object.offer_usages.size : object.offer_usages.count
    [object.usage_limit - used, 0].max
  end
end
