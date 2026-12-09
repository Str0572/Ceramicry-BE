class ShiprocketSyncShipmentStatusJob < ApplicationJob
  queue_as :default

  retry_on ShiprocketService::TransientError, wait: 20.seconds, attempts: 3

  def perform(shipment_id)
    shipment = ShiprocketShipment.find_by(id: shipment_id)
    return unless shipment
    return if shipment.awb_code.blank? && shipment.sr_shipment_id.blank?

    order = shipment.order
    service = ShiprocketService.new

    tracking_data =
      if shipment.awb_code.present?
        service.track_by_awb(shipment.awb_code, order: order, shiprocket_shipment: shipment)
      else
        service.track_by_shipment_id(shipment.sr_shipment_id, order: order, shiprocket_shipment: shipment)
      end

    td = tracking_data.is_a?(Hash) ? (tracking_data["tracking_data"] || {}) : {}
    latest_track = Array(td["shipment_track"]).last || {}
    activities = td["shipment_track_activities"] || []
    latest_activity = activities.first || {}

    status_text = (td["shipment_status"] || latest_track["current_status"] || tracking_data["current_status"]).to_s.strip
    event_id = latest_track["status_code"] || td["shipment_status_id"]
    track_url = td["track_url"].to_s.strip.presence
    etd = td["etd"] || latest_track["etd"]
    event_time = latest_activity["date"] || latest_track["updated_time_stamp"] || Time.current

    ShiprocketFulfillmentService.apply_tracking_update!(
      shiprocket_shipment: shipment,
      status_text: status_text,
      event_id: event_id,
      track_url: track_url,
      event_time: event_time,
      location: latest_activity["location"],
      activities: activities,
      etd: etd,
      source: "polling",
      raw_payload: tracking_data
    )
  rescue ShiprocketService::Error => e
    shipment&.update(last_error: e.message)
    Rails.logger.error("Shiprocket tracking error for shipment #{shipment_id}: #{e.message}")
  end
end
