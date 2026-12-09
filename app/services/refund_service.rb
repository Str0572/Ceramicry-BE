class RefundService
  class RefundError < StandardError; end

  def self.issue_refund!(order:, amount:, reason:, admin: nil, return_request: nil, gateway_sync: true)
    refund_amount = amount.to_d.round(2)
    raise RefundError, "Refund amount must be positive" if refund_amount <= 0
    raise RefundError, "Reason is required" if reason.blank?

    refund = nil
    credit_note = nil

    ActiveRecord::Base.transaction do
      order.lock!
      unless order.can_be_refunded?
        raise RefundError, "Order ##{order.order_number} is not eligible for refund in status #{order.status} / #{order.payment_status}"
      end

      txn = order.payment_transactions.where(status: %w[successful partially_refunded refund_pending]).order(created_at: :desc).first
      already_refunded = order.refunds.where(status: %w[initiated completed]).sum(:amount).to_d
      max_refundable = [(txn ? txn.amount.to_d : order.total_amount.to_d) - already_refunded, 0.to_d].max

      if refund_amount > max_refundable + 0.01.to_d
        raise RefundError, "Refund amount (₹#{refund_amount}) exceeds remaining refundable balance (₹#{max_refundable})"
      end

      refund = Refund.create!(
        order: order,
        payment_transaction: txn,
        return_request: return_request,
        amount: refund_amount,
        reason: reason,
        status: "pending",
        processed_by: admin
      )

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
        rescue CashfreeService::Error => e
          refund.update!(status: "failed", gateway_response: { error: e.message })
          raise RefundError, e.message
        end
      else
        # Local/COD/manual refund completion
        refund.update!(status: "completed", processed_at: Time.current)
      end

      total_refunded = order.refunds.where(status: %w[initiated completed]).sum(:amount).to_d
      full_refund = total_refunded >= (order.total_amount.to_d - 0.01.to_d)

      if txn
        txn.update!(status: full_refund ? "refunded" : "partially_refunded")
      end

      order.update!(
        payment_status: full_refund ? "payment_refunded" : "partially_refunded",
        refund_status: refund.status == "completed" ? "refunded" : "initiated"
      )

      if full_refund && order.status != "cancelled" && order.status != "refunded"
        target = refund.status == "completed" ? "refunded" : "refund_initiated"
        order.update_status!(target, notes: "Refund #{refund.refund_number} (#{reason})", created_by: admin)
      else
        order.log_activity!(
          activity_type: "refund_issued",
          description: "Refund #{refund.refund_number} of ₹#{refund_amount} (#{refund.status}) - #{reason}",
          actor: admin,
          visible_to_customer: true
        )
      end

      if order.invoice_number.present?
        tax_ratio = order.total_amount.to_d.positive? ? (refund_amount / order.total_amount.to_d) : 0.to_d
        credit_note = CreditNote.create!(
          order: order,
          return_request: return_request,
          refund: refund,
          original_invoice_number: order.invoice_number,
          subtotal_adjustment: (order.subtotal.to_d * tax_ratio).round(2),
          cgst_adjustment: (order.cgst_amount.to_d * tax_ratio).round(2),
          sgst_adjustment: (order.sgst_amount.to_d * tax_ratio).round(2),
          igst_adjustment: (order.igst_amount.to_d * tax_ratio).round(2),
          total_amount: refund_amount,
          reason: reason,
          issued_at: Time.current
        )
      end

      AuditLog.record!(
        action: "refund_issued",
        resource: refund,
        actor: admin,
        after_data: { order_number: order.order_number, amount: refund_amount.to_f, status: refund.status }
      )
    end

    NotificationService.notify(
      account: order.account,
      event_type: refund.status == "completed" ? "refund_completed" : "refund_initiated",
      title: "Refund #{refund.status == 'completed' ? 'Completed' : 'Initiated'} for Order ##{order.order_number}",
      message: "Refund #{refund.refund_number} of ₹#{refund_amount} has been #{refund.status}.",
      notifiable: order,
      action_url: "/orders/#{order.order_number}",
      idempotency_key: "refund_#{refund.id}_#{refund.status}"
    )

    [refund, credit_note]
  end
end
