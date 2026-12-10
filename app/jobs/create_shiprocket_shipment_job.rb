class CreateShiprocketShipmentJob < ApplicationJob
  queue_as :default

  retry_on ShiprocketService::TransientError, wait: 15.seconds, attempts: 3

  def perform(order_id, courier_id = nil, auto_assign_awb = true)
    order = Order.find_by(id: order_id)
    return unless order
    return if order.shiprocket_shipment.present?

    ShiprocketFulfillmentService.create_shipment!(
      order: order,
      courier_id: courier_id,
      auto_assign_awb: auto_assign_awb
    )
  rescue ShiprocketFulfillmentService::FulfillmentError, ShiprocketService::Error => e
    Rails.logger.error("CreateShiprocketShipmentJob Shiprocket error for order #{order_id}: #{e.message}")
    ShiprocketFulfillmentService.notify_admin_failure!(
      title: "Shiprocket Shipment Creation Failed for Order ##{order&.order_number || order_id}",
      message: e.message,
      order: order
    )
  end
end
