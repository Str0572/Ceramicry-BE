class ShiprocketStatusMapper
  SHIPMENT_RANK = {
    "created" => 10,
    "awb_assigned" => 20,
    "pickup_scheduled" => 30,
    "pickup_generated" => 35,
    "picked_up" => 40,
    "shipped" => 45,
    "in_transit" => 50,
    "reached_destination_hub" => 60,
    "out_for_delivery" => 70,
    "delivery_failed" => 72,
    "ndr_pending" => 74,
    "delivered" => 100,
    "rto_initiated" => 110,
    "rto_in_transit" => 120,
    "rto_delivered" => 130,
    "cancelled" => 140
  }.freeze

  class << self
    def normalize(event_id, status_text)
      text_status = from_text(status_text.to_s.downcase)
      return text_status if text_status

      case event_id.to_i
      when 1 then "created"
      when 2, 3, 4 then "pickup_scheduled"
      when 5, 41 then "pickup_generated"
      when 6, 42 then "picked_up"
      when 18 then "in_transit"
      when 19 then "reached_destination_hub"
      when 12, 17 then "out_for_delivery"
      when 7 then "delivered"
      when 8 then "cancelled"
      when 9 then "rto_initiated"
      when 10, 14, 15 then "rto_in_transit"
      when 16 then "rto_delivered"
      when 21, 22 then "ndr_pending"
      end
    end

    def from_webhook(event_id, status_text)
      to_order_status(normalize(event_id, status_text))
    end

    def from_tracking(tracking_data, status_text)
      event = tracking_data.dig("tracking_data", "shipment_track")&.last
      sr_status_code = event&.dig("status_code") || tracking_data.dig("tracking_data", "shipment_status_id")
      effective_text = status_text.presence || event&.dig("current_status")
      normalize(sr_status_code, effective_text)
    end

    def to_order_status(normalized)
      case normalized.to_s
      when "created", "awb_assigned", "pickup_scheduled", "pickup_generated"
        nil
      when "picked_up", "shipped"
        "shipped"
      when "in_transit", "reached_destination_hub"
        "in_transit"
      when "out_for_delivery"
        "out_for_delivery"
      when "delivered"
        "delivered"
      when "delivery_failed"
        "delivery_failed"
      when "ndr_pending"
        "ndr_pending"
      when "rto_initiated"
        "rto_initiated"
      when "rto_in_transit"
        "rto_in_transit"
      when "rto_delivered"
        "rto_delivered"
      when "cancelled"
        "cancelled"
      end
    end

    def stale_transition?(current_status, incoming_status)
      return false if current_status.blank? || incoming_status.blank?
      return false if current_status == incoming_status

      # Delivered, RTO Delivered, and Cancelled are terminal/post-delivery states that shouldn't regress to transit
      return true if current_status == "delivered" && !incoming_status.start_with?("rto")
      return true if current_status == "rto_delivered"
      return true if current_status == "cancelled"

      # Allow NDR <-> out_for_delivery reattempt loops and transitions into RTO
      if %w[out_for_delivery delivery_failed ndr_pending].include?(current_status) &&
         %w[out_for_delivery delivery_failed ndr_pending delivered rto_initiated rto_in_transit rto_delivered].include?(incoming_status)
        return false
      end

      SHIPMENT_RANK.fetch(incoming_status, 0) < SHIPMENT_RANK.fetch(current_status, 0)
    end

    private

    def from_text(text)
      return nil if text.blank?
      return "rto_delivered" if text.include?("rto delivered")
      return "rto_in_transit" if text.include?("rto in transit") || text.include?("rto-in-transit")
      return "rto_initiated" if text.include?("rto") || text.include?("return to origin")
      return "ndr_pending" if text.include?("ndr") || text.include?("undelivered")
      return "delivery_failed" if text.include?("delivery attempted") || text.include?("delivery failed") || text.include?("failed attempt")
      return "delivered" if text.include?("delivered")
      return "out_for_delivery" if text.include?("out for delivery") || text.include?("ofd")
      return "reached_destination_hub" if text.include?("reached destination") || text.include?("destination hub")
      return "in_transit" if text.include?("in transit") || text.include?("in-transit") || text.include?("dispatched") || text.include?("reached")
      return "picked_up" if text.include?("picked up") || text.include?("shipped")
      return "pickup_generated" if text.include?("pickup generated") || text.include?("manifest")
      return "pickup_scheduled" if text.include?("pickup scheduled") || text.include?("ready to ship")
      return "awb_assigned" if text.include?("awb assigned")
      return "cancelled" if text.include?("cancel")

      nil
    end
  end
end
