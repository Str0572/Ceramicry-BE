class ShiprocketShipment < ApplicationRecord
  STATUSES = %w[
    created
    awb_assigned
    pickup_scheduled
    pickup_generated
    picked_up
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
  has_many :shipment_tracking_events, dependent: :destroy
  has_many :ndr_records, dependent: :destroy
  has_many :rto_inspections, dependent: :nullify
  has_many :shiprocket_integration_logs, dependent: :nullify

  validates :order, presence: true
  validates :order_id, uniqueness: true
  validates :awb_code, uniqueness: true, allow_blank: true
  validates :sr_order_id, :sr_shipment_id, presence: true

  scope :active, -> { where.not(sr_shipment_id: nil) }
  scope :open_for_sync, -> { where(status: [ nil, "created", "awb_assigned", "pickup_scheduled", "pickup_generated", "picked_up", "shipped", "in_transit", "reached_destination_hub", "out_for_delivery", "delivery_failed", "ndr_pending", "rto_initiated", "rto_in_transit" ]) }
  scope :recent, -> { order(created_at: :desc) }

  def tracking_url
    read_attribute(:tracking_url).presence
  end

  def shipping_cost_variance
    return nil if estimated_shipping_cost.blank? || actual_shipping_cost.blank?

    (actual_shipping_cost.to_d - estimated_shipping_cost.to_d).round(2)
  end
end
