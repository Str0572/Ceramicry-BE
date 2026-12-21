module Api
  class PaymentsController < ApplicationController
    skip_before_action :authenticate_request, only: [ :cashfree_webhook ]

    WEBHOOK_MAX_AGE = 5.minutes

    def cashfree_webhook
      raw = request.raw_post
      signature = request.headers["x-webhook-signature"]
      timestamp = request.headers["x-webhook-timestamp"]

      service = CashfreeService.new
      unless service.verify_signature(signature: signature, payload: raw, timestamp: timestamp)
        Rails.logger.warn("Cashfree webhook signature mismatch")
        return head :unauthorized
      end
      return head :unauthorized unless fresh_timestamp?(timestamp)

      payload = JSON.parse(raw) rescue {}
      event_type = payload["type"].to_s.upcase
      order_number = payload.dig("data", "order", "order_id") || payload["order_id"]
      payment_status = (payload.dig("data", "payment", "payment_status") || payload["payment_status"]).to_s.upcase
      refund_status = payload.dig("data", "refund", "refund_status").to_s.upcase
      cf_payment_id = payload.dig("data", "payment", "cf_payment_id")
      cf_refund_id = payload.dig("data", "refund", "cf_refund_id")

      # event_time makes two genuinely different events with the same status distinct, while a Cashfree
      # retry of the same event (same event_time) is still recognised as a duplicate.
      event_time = payload["event_time"].presence || payload.dig("data", "payment", "payment_time").presence ||
                   payload.dig("data", "refund", "processed_at").presence || payload.dig("data", "refund", "created_at")
      event_key = Digest::SHA256.hexdigest("#{event_type}:#{order_number}:#{cf_payment_id}:#{cf_refund_id}:#{payment_status}:#{refund_status}:#{event_time}")
      existing_event = WebhookEvent.find_by(provider: "cashfree", event_key: event_key)
      return head :ok if existing_event&.status.in?(%w[processed ignored])

      webhook_record = existing_event || WebhookEvent.create!(
        provider: "cashfree", event_key: event_key, event_type: event_type.presence || payment_status,
        status: "received", payload: payload
      )

      order = order_number.present? ? Order.find_by(order_number: order_number) : nil
      unless order
        webhook_record.update!(status: "ignored", processed_at: Time.current)
        return head :ok
      end

      if event_type == "REFUND_STATUS_WEBHOOK" || refund_status.present?
        handle_refund_event(order, cf_refund_id, refund_status, payload)
      elsif event_type == "PAYMENT_SUCCESS_WEBHOOK" || payment_status == "SUCCESS"
        paid_amount = payload.dig("data", "payment", "payment_amount") || payload.dig("data", "order", "order_amount")
        result = PaymentConfirmationService.confirm!(
          order: order, amount: paid_amount, gateway_payment_id: cf_payment_id,
          gateway_response: payload, idempotency_key: "cf_wh_#{event_key}", source: "webhook"
        )
        if result.status == :amount_mismatch
          # Acknowledge (so Cashfree stops retrying) but keep the event visible as failed; the owner was alerted.
          webhook_record.update!(status: "failed", error_message: "Amount mismatch: expected #{order.total_amount}, got #{paid_amount}")
          return head :ok
        end
      elsif event_type.in?(%w[PAYMENT_FAILED_WEBHOOK PAYMENT_USER_DROPPED_WEBHOOK]) || payment_status.in?(%w[FAILED USER_DROPPED CANCELLED])
        handle_payment_failure(order, payload, event_key)
      end

      webhook_record.update!(status: "processed", processed_at: Time.current)
      head :ok
    rescue ActiveRecord::RecordNotUnique
      head :ok
    rescue StandardError => e
      webhook_record&.update(status: "failed", error_message: e.message.to_s.truncate(1000))
      AlertService.notify(title: "Cashfree webhook processing failed", message: e.message, severity: "critical",
                          context: { order_number: order_number })
      raise
    end

    # Lets the storefront check a payment after the Cashfree modal closes.
    def verify_payment
      order = current_user.orders.find_by(order_number: params[:order_number].to_s)
      return render_error("Order not found", status: :not_found, code: "not_found") unless order

      gateway = CashfreeService.new.verify_payment(order.order_number)
      gateway_status = gateway.is_a?(Hash) ? gateway["order_status"].to_s.upcase : "UNKNOWN"
      render_success(
        {
          order_number: order.order_number,
          gateway_status: gateway_status,
          paid: gateway_status == "PAID",
          payment_status: order.payment_status,
          status: order.status
        }
      )
    end

    private

    # Cashfree sends the timestamp in milliseconds; reject replays older than 5 minutes.
    def fresh_timestamp?(timestamp)
      return false if timestamp.blank?

      ts = timestamp.to_i
      ts /= 1000 if ts > 10_000_000_000
      (Time.current.to_i - ts).abs <= WEBHOOK_MAX_AGE.to_i
    end

    def handle_refund_event(order, cf_refund_id, refund_status, payload)
      order.with_lock do
        refund = order.refunds.find_by(gateway_refund_id: cf_refund_id.to_s) if cf_refund_id.present?
        refund ||= order.refunds.find_by(refund_number: payload.dig("data", "refund", "refund_id").to_s)
        unless refund
          # A refund we did not create (for example one issued from the Cashfree dashboard).
          record_external_refund(order, cf_refund_id, refund_status, payload)
          return
        end

        case refund_status
        when "SUCCESS"
          refund.update!(status: "completed", processed_at: Time.current, gateway_response: payload)
        when "CANCELLED", "FAILED"
          refund.update!(status: "failed", gateway_response: payload)
          AlertService.notify(title: "Refund #{refund.refund_number} failed at gateway", message: "Order #{order.order_number}",
                              severity: "critical")
          return
        else
          return
        end

        paid_total = order.payment_transactions.successful.sum(:amount).to_d
        paid_total = order.total_amount.to_d if paid_total.zero?
        completed = order.refunds.where(status: "completed").sum(:amount).to_d
        full = completed >= paid_total - 0.01.to_d
        order.update!(payment_status: full ? "payment_refunded" : "partially_refunded", refund_status: full ? "refunded" : "initiated")
        if full && order.status.in?(%w[delivered returned rto_delivered refund_pending refund_initiated return_approved])
          order.update_status!("refunded", notes: "Refund processed via Cashfree webhook.", created_by: nil)
        end
      end
    end

    # Books a refund that was created outside this app so the order, ledger and GST credit note stay correct.
    def record_external_refund(order, cf_refund_id, refund_status, payload)
      return unless refund_status.in?(%w[SUCCESS PENDING ONHOLD]) && cf_refund_id.present?

      info = payload.dig("data", "refund") || {}
      amount = info["refund_amount"].to_d.round(2)
      return if amount <= 0

      balance = RefundService.refundable_balance(order)
      refund = order.refunds.create!(
        payment_transaction: order.payment_transactions.successful.order(created_at: :desc).first,
        amount: amount,
        reason: info["refund_note"].presence || "Refund issued from Cashfree dashboard",
        status: refund_status == "SUCCESS" ? "completed" : "initiated",
        gateway_refund_id: cf_refund_id.to_s,
        gateway_response: payload,
        processed_at: refund_status == "SUCCESS" ? Time.current : nil
      )
      RefundService.finalize!(order: order, refund: refund, reason: refund.reason, admin: nil, return_request: nil)

      AlertService.notify(
        title: "Refund recorded from Cashfree dashboard (#{order.order_number})",
        message: "Refund #{refund.refund_number} of Rs #{amount} (#{refund.status}) was created outside the app and has been recorded.",
        severity: amount > balance + 0.01.to_d ? "critical" : "info",
        context: { order_number: order.order_number, cf_refund_id: cf_refund_id.to_s }
      )
    end

    def handle_payment_failure(order, payload, event_key)
      order.with_lock do
        return unless order.payment_status == "pending"

        PaymentLedgerService.record_failure!(order: order, gateway: "cashfree", gateway_response: payload, idempotency_key: "cf_wh_fail_#{event_key}")
        order.update!(payment_status: "failed")
        InventoryReservationService.release_for_order!(order: order, status: "released")
        order.update_status!("payment_failed", notes: "Payment was not completed.", created_by: nil) if order.status.in?(%w[pending pending_payment])
      end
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
