# One place that turns a verified gateway payment into an order state change.
# Used by the Cashfree webhook, the browser return URL and the reconciliation job, so all
# three behave the same way in every edge case:
#
# * amount mismatch            -> nothing changes, owner is alerted
# * payment after cancellation  -> order stays cancelled, full refund is started automatically
# * payment after hold expired  -> stock is taken now; if it is gone the order is cancelled and refunded
class PaymentConfirmationService
  Result = Struct.new(:status, :order, :message, keyword_init: true) do
    def success?
      status == :confirmed || status == :already_confirmed
    end
  end

  def self.confirm!(order:, amount:, gateway_payment_id: nil, gateway_response: {}, idempotency_key: nil, source: "gateway")
    if amount.present? && (amount.to_d - order.total_amount.to_d).abs > 0.01.to_d
      AlertService.notify(
        title: "Payment amount mismatch on #{order.order_number}",
        message: "Expected ₹#{order.total_amount}, gateway reported ₹#{amount} (#{source}). Order was not confirmed.",
        severity: "critical",
        context: { order_number: order.order_number, gateway_payment_id: gateway_payment_id }
      )
      return Result.new(status: :amount_mismatch, order: order, message: "Payment amount verification failed")
    end

    result = nil
    order.with_lock do
      PaymentLedgerService.record_success!(
        order: order, gateway: "cashfree", gateway_payment_id: gateway_payment_id&.to_s,
        amount: amount.presence || order.total_amount, gateway_response: gateway_response || {},
        idempotency_key: idempotency_key
      )
      order.update!(payment_status: "paid") if order.payment_pending? || order.failed?

      result =
        if order.cancelled?
          AutoRefundJob.perform_later(order.id, "Payment received for an order that was already cancelled")
          AlertService.notify(
            title: "Payment received for cancelled order #{order.order_number}",
            message: "A full refund has been started automatically.",
            context: { order_number: order.order_number, source: source }
          )
          Result.new(status: :refund_started, order: order, message: "This order was cancelled. Your payment will be refunded automatically.")
        elsif order.status.in?(%w[pending pending_payment payment_failed])
          confirm_order!(order, gateway_payment_id, source)
        else
          Result.new(status: :already_confirmed, order: order, message: "Payment already confirmed")
        end
    end

    OrderTrackingChannel.broadcast_order(order.reload)
    result
  end

  def self.confirm_order!(order, gateway_payment_id, source)
    note = gateway_payment_id.present? ? "Online payment confirmed via Cashfree #{source} (Ref: #{gateway_payment_id})." : "Online payment confirmed via Cashfree #{source}."
    Order.transaction(requires_new: true) do
      order.update_status!("confirmed", notes: note, created_by: nil)
    end
    remove_ordered_items_from_cart!(order)
    Result.new(status: :confirmed, order: order, message: "Order placed and payment verified successfully")
  rescue InventoryReservationService::InsufficientStockError, InventoryService::InsufficientStockError => e
    order.reload
    order.update_status!("cancelled", notes: "Payment arrived after the stock hold expired and the item sold out. Full refund initiated.", created_by: nil)
    AlertService.notify(
      title: "Paid order #{order.order_number} cancelled: out of stock",
      message: "#{e.message}. Payment arrived after the 15-minute hold expired; an automatic refund was started.",
      severity: "critical",
      context: { order_number: order.order_number }
    )
    Result.new(status: :refund_started, order: order,
               message: "Sorry, an item sold out before your payment completed. A full refund has been started.")
  end

  # Online orders keep the cart until payment succeeds; now remove what was bought.
  def self.remove_ordered_items_from_cart!(order)
    cart = order.account&.cart
    return unless cart

    order.order_items.each do |oi|
      item = cart.cart_items.find_by(product_id: oi.product_id, variant_id: oi.variant_id)
      next unless item

      remaining = item.qty - oi.quantity
      remaining.positive? ? item.update!(qty: remaining) : item.destroy!
    end
    cart.update_columns(offer_code: nil, updated_at: Time.current) if order.offer_id.present?
  end
end
