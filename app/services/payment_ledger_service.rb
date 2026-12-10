class PaymentLedgerService
  def self.record_initiated!(order:, gateway:, gateway_order_id: nil, idempotency_key: nil)
    if idempotency_key.present? && PaymentTransaction.exists?(idempotency_key: idempotency_key)
      return PaymentTransaction.find_by(idempotency_key: idempotency_key)
    end

    PaymentTransaction.create!(
      order: order,
      account: order.account,
      gateway: gateway,
      gateway_order_id: gateway_order_id || order.order_number,
      payment_method: order.payment_method || "online_payment",
      amount: order.total_amount,
      status: "initiated",
      idempotency_key: idempotency_key
    )
  end

  def self.record_success!(order:, gateway:, gateway_payment_id: nil, amount: nil, gateway_response: {}, idempotency_key: nil, gateway_fee: 0)
    ActiveRecord::Base.transaction do
      if idempotency_key.present? && PaymentTransaction.exists?(idempotency_key: idempotency_key)
        return PaymentTransaction.find_by(idempotency_key: idempotency_key)
      end

      existing = order.payment_transactions.find_by(gateway_payment_id: gateway_payment_id) if gateway_payment_id.present?
      if existing&.status == "successful"
        return existing
      end

      txn = order.payment_transactions.where(status: %w[initiated pending authorized]).order(created_at: :desc).first
      if txn
        txn.update!(
          gateway_payment_id: gateway_payment_id || txn.gateway_payment_id,
          status: "successful",
          gateway_fee: gateway_fee.to_d,
          gateway_response: gateway_response || {},
          verified_at: Time.current,
          idempotency_key: idempotency_key || txn.idempotency_key
        )
      else
        txn = PaymentTransaction.create!(
          order: order,
          account: order.account,
          gateway: gateway,
          gateway_order_id: order.order_number,
          gateway_payment_id: gateway_payment_id,
          payment_method: order.payment_method || "online_payment",
          amount: (amount || order.total_amount).to_d,
          gateway_fee: gateway_fee.to_d,
          status: "successful",
          gateway_response: gateway_response || {},
          verified_at: Time.current,
          idempotency_key: idempotency_key
        )
      end

      PaymentReconciliation.create!(
        order: order,
        payment_transaction: txn,
        reconciliation_date: Date.current,
        expected_amount: order.total_amount,
        gateway_amount: txn.amount,
        gateway_fee: txn.gateway_fee,
        settlement_amount: [ txn.amount - txn.gateway_fee, 0.to_d ].max,
        status: (txn.amount - order.total_amount).abs <= 0.01.to_d ? "matched" : "discrepancy",
        discrepancy_reason: (txn.amount - order.total_amount).abs <= 0.01.to_d ? nil : "Amount mismatch"
      )

      txn
    end
  end

  def self.record_failure!(order:, gateway:, gateway_response: {}, idempotency_key: nil)
    return if idempotency_key.present? && PaymentTransaction.exists?(idempotency_key: idempotency_key)

    txn = order.payment_transactions.where(status: %w[initiated pending]).order(created_at: :desc).first
    if txn
      txn.update!(status: "failed", gateway_response: gateway_response || {}, idempotency_key: idempotency_key || txn.idempotency_key)
    else
      PaymentTransaction.create!(
        order: order,
        account: order.account,
        gateway: gateway,
        gateway_order_id: order.order_number,
        payment_method: order.payment_method || "online_payment",
        amount: order.total_amount,
        status: "failed",
        gateway_response: gateway_response || {},
        idempotency_key: idempotency_key
      )
    end
  end
end
