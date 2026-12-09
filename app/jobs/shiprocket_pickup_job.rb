class ShiprocketPickupJob < ApplicationJob
  queue_as :default

  retry_on ShiprocketService::TransientError, wait: 30.seconds, attempts: 3

  def perform(shiprocket_shipment_id)
    shipment = ShiprocketShipment.find_by(id: shiprocket_shipment_id)
    return unless shipment
    return if shipment.pickup_status == "scheduled" || shipment.awb_code.blank?

    ShiprocketFulfillmentService.request_pickup!(shiprocket_shipment: shipment)
  rescue ShiprocketFulfillmentService::FulfillmentError => e
    Rails.logger.error("ShiprocketPickupJob failed for shipment #{shiprocket_shipment_id}: #{e.message}")
  end
end
