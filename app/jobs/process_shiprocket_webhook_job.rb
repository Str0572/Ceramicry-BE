class ProcessShiprocketWebhookJob < ApplicationJob
  queue_as :default

  retry_on ShiprocketService::TransientError, wait: 15.seconds, attempts: 3

  def perform(webhook_event_id)
    webhook_record = WebhookEvent.find_by(id: webhook_event_id)
    return unless webhook_record
    return if webhook_record.status == "processed"

    payload = webhook_record.payload.is_a?(Hash) ? webhook_record.payload : {}
    data = payload["data"].is_a?(Hash) ? payload["data"] : {}

    awb_code = (data["awb_code"] || data["awb"] || payload["awb_code"] || payload["awb"]).to_s.strip.presence
    shipment_id = (data["shipment_id"] || payload["shipment_id"]).to_s.strip.presence
    sr_order_id = (data["order_id"] || payload["order_id"]).to_s.strip.presence
    status_text = (data["current_status"] || payload["current_status"] || payload["shipment_status"]).to_s.strip
    event_id = data["current_status_id"] || payload["current_status_id"] || payload["shipment_status_id"]
    track_url = (data["track_url"] || payload["track_url"]).to_s.strip.presence
    event_time = data["current_timestamp"] || payload["current_timestamp"] || data["timestamp"] || payload["timestamp"]
    location = (data["location"] || payload["location"]).to_s.strip.presence
    activities = data["scans"] || payload["scans"] || data["shipment_track_activities"] || payload["shipment_track_activities"] || []
    etd = data["etd"] || payload["etd"]
    shipping_cost = data["freight_charges"] || payload["freight_charges"]

    shipment = find_shipment(awb_code: awb_code, shipment_id: shipment_id, sr_order_id: sr_order_id)
    if shipment.nil?
      return_request = find_return_request(awb_code: awb_code, shipment_id: shipment_id)
      if return_request
        ReturnPickupService.apply_tracking!(return_request: return_request, normalized_status: ShiprocketStatusMapper.normalize(event_id, status_text))
        webhook_record.update!(status: "processed", error_message: nil, processed_at: Time.current)
      else
        webhook_record.update!(status: "ignored", processed_at: Time.current)
      end
      return
    end

    ShiprocketFulfillmentService.apply_tracking_update!(
      shiprocket_shipment: shipment,
      status_text: status_text,
      event_id: event_id,
      track_url: track_url,
      event_time: event_time,
      location: location,
      activities: activities,
      etd: etd,
      shipping_cost: shipping_cost,
      source: "webhook",
      raw_payload: payload
    )

    webhook_record.update!(status: "processed", error_message: nil, processed_at: Time.current)
  rescue => e
    webhook_record&.update(status: "failed", error_message: e.message.to_s.truncate(1000))
    ShiprocketFulfillmentService.notify_admin_failure!(
      title: "Shiprocket Webhook Processing Failed (Event ##{webhook_event_id})",
      message: e.message
    )
    raise
  end

  private

  def find_return_request(awb_code:, shipment_id:)
    return ReturnRequest.find_by(return_awb_code: awb_code) if awb_code.present? && ReturnRequest.exists?(return_awb_code: awb_code)

    ReturnRequest.find_by(sr_return_shipment_id: shipment_id) if shipment_id.present?
  end

  def find_shipment(awb_code:, shipment_id:, sr_order_id:)
    return ::ShiprocketShipment.find_by(awb_code: awb_code) if awb_code.present? && ::ShiprocketShipment.exists?(awb_code: awb_code)
    return ::ShiprocketShipment.find_by(sr_shipment_id: shipment_id) if shipment_id.present? && ::ShiprocketShipment.exists?(sr_shipment_id: shipment_id)

    if sr_order_id.present?
      ::ShiprocketShipment.find_by(sr_order_id: sr_order_id) ||
        Order.find_by(order_number: sr_order_id)&.shiprocket_shipment
    end
  end
end
