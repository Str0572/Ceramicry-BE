class PaymentReconciliationJob < ApplicationJob
  queue_as :default

  def perform
    return if ENV["CASHFREE_APP_ID"].blank? || ENV["CASHFREE_SECRET_KEY"].blank?

    service = CashfreeService.new
    Order.where(payment_method: "online_payment", payment_status: "pending")
         .where("created_at >= ?", 48.hours.ago)
         .find_each do |order|
      resp = service.verify_payment(order.order_number)
      next unless resp.is_a?(Hash)

      cf_status = resp["order_status"].to_s.upcase
      if cf_status == "PAID" && (resp["order_amount"].to_d - order.total_amount.to_d).abs <= 0.01.to_d
        order.with_lock do
          PaymentLedgerService.record_success!(
            order: order,
            gateway: "cashfree",
            amount: resp["order_amount"],
            gateway_response: resp,
            idempotency_key: "reconcile_#{order.order_number}"
          )
          order.update!(payment_status: "paid") unless order.paid?
          order.update_status!("confirmed", notes: "Reconciled paid status via Cashfree job", created_by: nil) if order.status.in?(%w[pending pending_payment])
        end
      elsif cf_status.in?(%w[EXPIRED TERMINATED FAILED])
        order.with_lock do
          PaymentLedgerService.record_failure!(order: order, gateway: "cashfree", gateway_response: resp, idempotency_key: "reconcile_fail_#{order.order_number}")
          order.update!(payment_status: "failed")
          InventoryReservationService.release_for_order!(order: order, status: "released")
        end
      end
    rescue => e
      Rails.logger.error("[PaymentReconciliationJob] order #{order.order_number}: #{e.message}")
    end
  end
end
