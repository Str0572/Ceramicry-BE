class Shipment < ApplicationRecord
  CARRIERS = %w[shiprocket].freeze
  STATUSES = %w[
    pending
    packed
    ready_to_ship
    shipped
    in_transit
    reached_destination_hub
    out_for_delivery
    delivered
    delivery_failed
    ndr_pending
    rto_initiated
    rto_in_transit
    rto_delivered
    cancelled
  ].freeze

  belongs_to :order
  belongs_to :shiprocket_shipment, optional: true
  has_many :shipment_items, dependent: :destroy
  has_many :order_items, through: :shipment_items

  validates :shipment_number, presence: true, uniqueness: true
  validates :carrier, inclusion: { in: CARRIERS }
  validates :status, inclusion: { in: STATUSES }

  before_validation :assign_shipment_number, on: :create

  scope :recent, -> { order(created_at: :desc) }

  private

  def assign_shipment_number
    self.shipment_number ||= "SHP#{Time.current.strftime('%Y%m%d')}#{SecureRandom.alphanumeric(4).upcase}"
  end
end
