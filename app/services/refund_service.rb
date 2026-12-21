# Issues refunds in three steps so money and records can never drift apart:
#
#   1. Lock the order, validate the amount and commit a Refund row in "pending" state.
#      Pending refunds count against the refundable balance, so a second click or a
#      retry cannot refund the same money twice.
#   2. Call the payment gateway OUTSIDE any database transaction. The refund number is
#      sent as the gateway's idempotency key, so retrying the call is safe.
#   3. Record the gateway result, update the order and issue the GST credit note.
class RefundService
  class RefundError < StandardError; end

  COUNTED_STATUSES = %w[pending initiated completed].freeze

  def self.refundable_balance(order)
    paid = order.payment_transactions.where(status: %w[successful partially_refunded refund_pending refunded]).sum(:amount).to_d
    paid = order.total_amount.to_d if paid.zero? && order.cash_on_delivery? && order.paid?
    [ paid - order.refunds.where(status: COUNTED_STATUSES).sum(:amount).to_d, 0.to_d ].max
  end

  def self.issue_refund!(order:, amount:, reason:, admin: nil, return_request: nil, gateway_sync: true)
    refund_amount = amount.to_d.round(2)
    raise RefundError, "Refund amount must be positive" if refund_amount <= 0
    raise RefundError, "Reason is required" if reason.blank?

    # Step 1: reserve the refund.
    refund = ActiveRecord::Base.transaction do
      order.lock!
      unless order.can_be_refunded?
        raise RefundError, "Order ##{order.order_number} is not eligible for refund in status #{order.status} / #{order.payment_status}"
      end

      max_refundable = refundable_balance(order)
      if refund_amount > max_refundable + 0.01.to_d
        raise RefundError, "Refund amount (₹#{refund_amount}) exceeds remaining refundable balance (₹#{max_refundable})"
      end

      Refund.create!(
        order: order,
        payment_transaction: order.payment_transactions.successful.order(created_at: :desc).first,
        return_request: return_request,
        amount: refund_amount,
        reason: reason,
        status: "pending",
        processed_by: admin
      )
    end

    # Step 2: talk to the gateway with no locks held.
    if order.online_payment? && gateway_sync && ENV["CASHFREE_APP_ID"].present? && ENV["CASHFREE_SECRET_KEY"].present?
      begin
        cf_resp = CashfreeService.new.create_refund(
          order_number: order.order_number,
          refund_id: refund.refund_number,
          amount: refund_amount,
          note: reason
        )
        cf_status = cf_resp["refund_status"].to_s.upcase
        refund.update!(
          status: cf_status == "SUCCESS" ? "completed" : "initiated",
          gateway_refund_id: cf_resp["cf_refund_id"]&.to_s,
          gateway_response: cf_resp,
          processed_at: cf_status == "SUCCESS" ? Time.current : nil
        )
      rescue Net::OpenTimeout, Net::ReadTimeout, HTTParty::Error, SocketError, Errno::ECONNRESET => e
        # We do not know whether Cashfree received the request, so the refund stays "pending" (still counted
        # against the balance, so it cannot be refunded twice) until the status check settles it.
        refund.update!(gateway_response: { error: e.message, unconfirmed: true })
        RefundStatusCheckJob.set(wait: 2.minutes).perform_later(refund.id)
        AlertService.notify(title: "Refund #{refund.refund_number} could not be confirmed (#{order.order_number})",
                            message: "#{e.message}. It will be checked with Cashfree automatically.", severity: "warning",
                            context: { refund_number: refund.refund_number })
        raise RefundError, "The payment gateway did not respond. The refund is being checked automatically; please do not retry."
      rescue CashfreeService::Error => e
        refund.update!(status: "failed", gateway_response: { error: e.message })
        AlertService.notify(title: "Refund failed for #{order.order_number}", message: e.message, severity: "critical",
                            context: { refund_number: refund.refund_number })
        raise RefundError, e.message
      end
    else
      # COD / manual refunds are settled outside the gateway.
      refund.update!(status: "completed", processed_at: Time.current)
    end

    # Step 3: books and documents.
    credit_note = finalize!(order: order, refund: refund, reason: reason, admin: admin, return_request: return_request)

    NotificationService.notify(
      account: order.account,
      event_type: refund.status == "completed" ? "refund_completed" : "refund_initiated",
      title: "Refund #{refund.status == 'completed' ? 'Completed' : 'Initiated'} for Order ##{order.order_number}",
      message: "Refund #{refund.refund_number} of ₹#{refund_amount} has been #{refund.status}.",
      notifiable: order,
      action_url: "/orders/#{order.order_number}",
      idempotency_key: "refund_#{refund.id}_#{refund.status}"
    )

    [ refund, credit_note ]
  end

  def self.finalize!(order:, refund:, reason:, admin:, return_request:)
    ActiveRecord::Base.transaction do
      order.lock!
      paid_total = order.payment_transactions.successful.sum(:amount).to_d
      paid_total = order.total_amount.to_d if paid_total.zero?
      refunded_total = order.refunds.where(status: %w[initiated completed]).sum(:amount).to_d
      full_refund = refunded_total >= (paid_total - 0.01.to_d)

      refund.payment_transaction&.update!(status: full_refund ? "refunded" : "partially_refunded")
      order.update!(
        payment_status: full_refund ? "payment_refunded" : "partially_refunded",
        refund_status: refund.status == "completed" ? "refunded" : "initiated"
      )

      if full_refund && !%w[cancelled refunded].include?(order.status)
        target = refund.status == "completed" ? "refunded" : "refund_initiated"
        order.update_status!(target, notes: "Refund #{refund.refund_number} (#{reason})", created_by: admin)
      else
        order.log_activity!(
          activity_type: "refund_issued",
          description: "Refund #{refund.refund_number} of ₹#{refund.amount} (#{refund.status}) - #{reason}",
          actor: admin,
          visible_to_customer: true
        )
      end

      credit_note = CreditNoteBuilder.build!(order: order, refund: refund, reason: reason, return_request: return_request) if order.invoice_number.present?

      AuditLog.record!(
        action: "refund_issued",
        resource: refund,
        actor: admin,
        after_data: { order_number: order.order_number, amount: refund.amount.to_f, status: refund.status }
      )
      credit_note
    end
  end
end
