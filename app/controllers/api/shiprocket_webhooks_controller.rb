module Api
  class ShiprocketWebhooksController < ApplicationController
    skip_before_action :authenticate_request

    def receive
      unless valid_webhook_secret?
        Rails.logger.warn("Shiprocket webhook unauthorized attempt")
        AlertService.notify(
          title: "Unauthorized Shiprocket webhook attempt",
          message: "Incoming Shiprocket webhook failed signature/secret verification.",
          severity: "warning"
        )
        return head :unauthorized
      end

      raw = request.raw_post
      payload = JSON.parse(raw)
      return render_error("Invalid JSON payload", status: :bad_request, code: "bad_request") unless payload.is_a?(Hash)

      data = payload["data"].is_a?(Hash) ? payload["data"] : {}

      awb_code = (data["awb_code"] || data["awb"] || payload["awb_code"] || payload["awb"]).to_s.strip.presence
      shipment_id = (data["shipment_id"] || payload["shipment_id"]).to_s.strip.presence
      sr_order_id = (data["order_id"] || payload["order_id"]).to_s.strip.presence
      status_text = (data["current_status"] || payload["current_status"] || payload["shipment_status"]).to_s.strip
      event_id = data["current_status_id"] || payload["current_status_id"] || payload["shipment_status_id"]
      event_ts = data["current_timestamp"] || payload["current_timestamp"] || data["timestamp"] || payload["timestamp"]

      if awb_code.blank? && shipment_id.blank? && sr_order_id.blank?
        return render_error("Missing AWB or Shipment ID", status: :bad_request, code: "bad_request")
      end

      event_key = Digest::SHA256.hexdigest("#{awb_code}:#{shipment_id}:#{sr_order_id}:#{event_id}:#{status_text}:#{event_ts}")
      existing_event = WebhookEvent.find_by(provider: "shiprocket", event_key: event_key)
      if existing_event&.status == "processed"
        return render_success({ deduplicated: true })
      end

      webhook_record = existing_event || WebhookEvent.create!(
        provider: "shiprocket",
        event_key: event_key,
        event_type: status_text.presence || event_id.to_s,
        status: "received",
        payload: ShiprocketIntegrationLog.sanitize_payload(payload)
      )

      if Rails.env.test?
        ProcessShiprocketWebhookJob.perform_now(webhook_record.id)
      else
        ProcessShiprocketWebhookJob.perform_later(webhook_record.id)
      end

      render_success({ queued: !Rails.env.test? })
    rescue JSON::ParserError
      render_error("Malformed JSON payload", status: :bad_request, code: "bad_request")
    rescue ActiveRecord::RecordNotUnique
      render_success({ deduplicated: true })
    end

    private

    def valid_webhook_secret?
      expected = ENV["SHIPROCKET_WEBHOOK_SECRET"].presence
      return !Rails.env.production? if expected.nil?

      provided = request.headers["X-Api-Key"].presence ||
                 request.headers["X-Shiprocket-Token"].presence ||
                 request.headers["Authorization"]&.split(" ")&.last
      return false if provided.blank?

      provided.bytesize == expected.bytesize && ActiveSupport::SecurityUtils.secure_compare(provided, expected)
    end
  end
end
