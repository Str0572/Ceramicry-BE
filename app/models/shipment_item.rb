class ShipmentItem < ApplicationRecord
  belongs_to :shipment
  belongs_to :order_item

  validates :quantity, numericality: { only_integer: true, greater_than: 0 }
  validates :order_item_id, uniqueness: { scope: :shipment_id }
end
