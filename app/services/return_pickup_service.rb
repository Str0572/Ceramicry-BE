# Books a Shiprocket reverse pickup for an approved return and keeps the return request in sync.
class ReturnPickupService
  class PickupError < StandardError; end

  def self.book!(return_request:, admin: nil, courier_id: nil)
    return_request.reload
    raise PickupError, "Return #{return_request.return_number} is not approved" unless return_request.status == "approved"
    raise PickupError, "A pickup is already booked (AWB #{return_request.return_awb_code})" if return_request.return_awb_code.present?

    service = ShiprocketService.new
    order_data = service.create_return_order_for(return_request)
    shipment_id = order_data["shipment_id"] || order_data.dig("shipments", 0, "id")
    raise PickupError, "Shiprocket did not return a shipment id" if shipment_id.blank?

    return_request.update!(sr_return_order_id: (order_data["order_id"] || order_data["orderid"]).to_s,
                           sr_return_shipment_id: shipment_id.to_s)

    awb = service.assign_return_courier(shipment_id, courier_id: courier_id, order: return_request.order)
    data = awb.dig("response", "data") || {}
    awb_code = data["awb_code"].to_s.strip.presence
    raise PickupError, (data["awb_assign_error"] || "Shiprocket did not assign an AWB") if awb_code.blank?

    return_request.update!(
      status: "pickup_scheduled",
      return_awb_code: awb_code,
      return_courier_name: data["courier_name"].presence || "Assigned courier",
      return_pickup_booked_at: Time.current,
      return_pickup_error: nil
    )
    return_request.order.log_activity!(
      activity_type: "return_pickup_scheduled",
      description: "Return pickup booked with #{return_request.return_courier_name} (AWB #{awb_code})",
      actor: admin,
      visible_to_customer: true
    )
    NotificationService.notify(
      account: return_request.account,
      event_type: "return_pickup_scheduled",
      title: "Pickup scheduled for return #{return_request.return_number}",
      message: "#{return_request.return_courier_name} will collect your package (AWB #{awb_code}). Please keep it packed.",
      notifiable: return_request.order,
      action_url: "/orders/#{return_request.order.order_number}",
      idempotency_key: "return_pickup_#{return_request.id}"
    )
    return_request
  rescue ShiprocketService::Error, PickupError => e
    return_request.update_columns(return_pickup_error: e.message.to_s.truncate(500), updated_at: Time.current)
    AlertService.notify(
      title: "Return pickup booking failed for #{return_request.return_number}",
      message: e.message,
      severity: "critical",
      context: { return_number: return_request.return_number, order_number: return_request.order.order_number }
    )
    raise PickupError, e.message
  end

  # Courier status updates for the return shipment (from the Shiprocket webhook).
  def self.apply_tracking!(return_request:, normalized_status:)
    case normalized_status
    when "delivered"
      return return_request unless return_request.status.in?(%w[approved pickup_scheduled])

      ReturnProcessingService.mark_received!(return_request: return_request, admin: nil)
    when "cancelled", "rto_initiated"
      return_request.update_columns(return_pickup_error: "Courier reported #{normalized_status}; please rebook the pickup.", updated_at: Time.current)
      AlertService.notify(title: "Return pickup problem: #{return_request.return_number}",
                          message: "Courier reported #{normalized_status}.", severity: "warning")
    end
    return_request
  end
end
