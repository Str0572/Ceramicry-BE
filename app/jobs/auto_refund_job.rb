# Refunds whatever is still refundable on a cancelled, prepaid order.
class AutoRefundJob < ApplicationJob
  queue_as :default
  retry_on RefundService::RefundError, wait: :polynomially_longer, attempts: 5

  def perform(order_id, reason = "Order cancelled")
    order = Order.find_by(id: order_id)
    return unless order&.cancelled? && order.online_payment?
    return unless %w[paid partially_refunded].include?(order.payment_status)

    remaining = RefundService.refundable_balance(order)
    return if remaining <= 0.01.to_d

    RefundService.issue_refund!(order: order, amount: remaining, reason: reason)
  rescue RefundService::RefundError => e
    AlertService.notify(
      title: "Automatic refund failed for #{order&.order_number}",
      message: e.message,
      severity: "critical",
      context: { order_id: order_id }
    )
    raise
  end
end
