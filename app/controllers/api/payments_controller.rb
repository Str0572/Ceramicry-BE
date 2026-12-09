module Api
  class PaymentsController < ApplicationController
    skip_before_action :verify_authenticity_token
    before_action :authenticate_request, except: [:cashfree_webhook]

    def cashfree_webhook
      raw = request.raw_post
      signature = request.headers["x-webhook-signature"] || request.headers["X-Webhook-Signature"]
      timestamp = request.headers["x-webhook-timestamp"] || request.headers["X-Webhook-Timestamp"]

      service = CashfreeService.new
      unless service.verify_signature(signature: signature, payload: raw, timestamp: timestamp)
        Rails.logger.warn("Cashfree webhook signature mismatch")
        return head :unauthorized
      end

      payload = JSON.parse(raw) rescue {}
      event_type = payload["type"].to_s.upcase
      order_number = payload.dig("data", "order", "order_id") || payload["order_id"]
      payment_status = (payload.dig("data", "payment", "payment_status") || payload["payment_status"]).to_s.upcase
      refund_status = payload.dig("data", "refund", "refund_status").to_s.upcase
      cf_payment_id = payload.dig("data", "payment", "cf_payment_id")
      cf_refund_id = payload.dig("data", "refund", "cf_refund_id")

      event_key = Digest::SHA256.hexdigest("#{event_type}:#{order_number}:#{cf_payment_id}:#{cf_refund_id}:#{payment_status}:#{refund_status}")
      existing_event = WebhookEvent.find_by(provider: "cashfree", event_key: event_key)
      return head :ok if existing_event&.status == "processed"

      webhook_record = existing_event || WebhookEvent.create!(
        provider: "cashfree",
        event_key: event_key,
        event_type: event_type.presence || payment_status,
        status: "received",
        payload: payload
      )

      if order_number.blank?
        webhook_record.update!(status: "ignored", processed_at: Time.current)
        return head :ok
      end

      order = Order.find_by(order_number: order_number)
      if order.nil?
        webhook_record.update!(status: "ignored", processed_at: Time.current)
        return head :ok
      end

      order.with_lock do
        if event_type == "REFUND_STATUS_WEBHOOK" || refund_status == "SUCCESS"
          if refund_status == "SUCCESS" && (order.paid? || order.partially_refunded?)
            refund_record = order.refunds.find_by(gateway_refund_id: cf_refund_id.to_s) if cf_refund_id.present?
            refund_record&.update!(status: "completed", processed_at: Time.current, gateway_response: payload)
            should_mark_refunded = %w[delivered returned cancelled rto_delivered refund_pending refund_initiated].include?(order.status)
            order.update!(payment_status: "payment_refunded", refund_status: "refunded")
            if should_mark_refunded && order.status != "cancelled" && order.status != "refunded"
              order.update_status!("refunded", notes: "Refund processed via Cashfree webhook.", created_by: nil)
            end
          end
        elsif event_type == "PAYMENT_SUCCESS_WEBHOOK" || payment_status == "SUCCESS"
          paid_amount = (payload.dig("data", "order", "order_amount") || payload.dig("data", "payment", "payment_amount"))
          if paid_amount.present? && (paid_amount.to_d - order.total_amount.to_d).abs > 0.01.to_d
            Rails.logger.error("[CASHFREE WEBHOOK AMOUNT MISMATCH] order=#{order_number} expected=#{order.total_amount} paid=#{paid_amount}")
            webhook_record.update!(status: "failed", error_message: "Amount mismatch: expected #{order.total_amount}, got #{paid_amount}")
            return head :unprocessable_entity
          end

          PaymentLedgerService.record_success!(
            order: order,
            gateway: "cashfree",
            gateway_payment_id: cf_payment_id&.to_s,
            amount: paid_amount || order.total_amount,
            gateway_response: payload,
            idempotency_key: "cf_wh_#{event_key}"
          )

          order.update!(payment_status: "paid") unless order.paid?
          if order.status.in?(%w[pending pending_payment payment_failed])
            note = cf_payment_id.present? ? "Payment confirmed via Cashfree webhook (Ref: #{cf_payment_id})." : "Payment confirmed via Cashfree webhook."
            order.update_status!("confirmed", notes: note, created_by: nil)
          end
        elsif event_type.in?(%w[PAYMENT_FAILED_WEBHOOK PAYMENT_USER_DROPPED_WEBHOOK]) || payment_status.in?(%w[FAILED USER_DROPPED CANCELLED])
          if order.payment_status == "payment_pending"
            PaymentLedgerService.record_failure!(
              order: order,
              gateway: "cashfree",
              gateway_response: payload,
              idempotency_key: "cf_wh_fail_#{event_key}"
            )
            order.update!(payment_status: "failed")
            InventoryReservationService.release_for_order!(order: order, status: "released")
            NotificationService.notify(
              account: order.account,
              event_type: "payment_failed",
              title: "Payment Failed for Order ##{order.order_number}",
              message: "Your payment could not be completed. You can retry payment from Order Details.",
              notifiable: order,
              action_url: "/orders/#{order.order_number}",
              idempotency_key: "payment_failed_#{order.id}"
            )
            OrderTrackingChannel.broadcast_order(order.reload)
          end
        end
      end

      webhook_record.update!(status: "processed", processed_at: Time.current)
      head :ok
    rescue ActiveRecord::RecordNotUnique
      head :ok
    rescue => e
      webhook_record&.update(status: "failed", error_message: e.message)
      raise
    end

    def verify_payment
      order_number = params[:id].to_s
      order = current_user.orders.find_by(order_number: order_number) || current_user.orders.find_by(id: order_number)
      unless order
        return render json: { success: false, errors: ["Order not found"] }, status: :not_found
      end

      service = CashfreeService.new
      verify_response = service.verify_payment(order.order_number)
      render json: { success: true, data: verify_response }, status: :ok
    end
  end
end
