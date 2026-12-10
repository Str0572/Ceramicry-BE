# Safety net for missed webhooks: asks Cashfree about recent unpaid online orders.
class PaymentReconciliationJob < ApplicationJob
  queue_as :default

  def perform
    return if ENV["CASHFREE_APP_ID"].blank? || ENV["CASHFREE_SECRET_KEY"].blank?

    service = CashfreeService.new
    Order.where(payment_method: "online_payment", payment_status: %w[pending failed])
         .where("created_at >= ?", 48.hours.ago)
         .find_each do |order|
      resp = service.verify_payment(order.order_number)
      next unless resp.is_a?(Hash)

      case resp["order_status"].to_s.upcase
      when "PAID"
        PaymentConfirmationService.confirm!(
          order: order, amount: resp["order_amount"], gateway_payment_id: resp["cf_order_id"],
          gateway_response: resp, idempotency_key: "reconcile_#{order.order_number}", source: "reconciliation"
        )
      when "EXPIRED", "TERMINATED"
        order.with_lock do
          next unless order.payment_status == "pending"

          PaymentLedgerService.record_failure!(order: order, gateway: "cashfree", gateway_response: resp, idempotency_key: "reconcile_fail_#{order.order_number}")
          order.update!(payment_status: "failed")
          InventoryReservationService.release_for_order!(order: order, status: "released")
          order.update_status!("payment_failed", notes: "Payment session expired.", created_by: nil) if order.status.in?(%w[pending pending_payment])
        end
      end
    rescue StandardError => e
      Rails.logger.error("[PaymentReconciliationJob] order #{order.order_number}: #{e.message}")
      Sentry.capture_exception(e) if defined?(Sentry) && Sentry.initialized?
    end
  end
end
