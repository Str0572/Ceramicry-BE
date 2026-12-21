# Settles a refund whose gateway call timed out by asking Cashfree what happened.
class RefundStatusCheckJob < ApplicationJob
  queue_as :default

  MAX_CHECKS = 6

  def perform(refund_id, attempt = 1)
    refund = Refund.find_by(id: refund_id)
    return unless refund&.status == "pending"

    data = CashfreeService.new.get_refund(order_number: refund.order.order_number, refund_id: refund.refund_number)
    status = data["refund_status"].to_s.upcase

    case status
    when "SUCCESS", "PENDING", "ONHOLD"
      refund.update!(
        status: status == "SUCCESS" ? "completed" : "initiated",
        gateway_refund_id: data["cf_refund_id"]&.to_s.presence || refund.gateway_refund_id,
        gateway_response: data,
        processed_at: status == "SUCCESS" ? Time.current : nil
      )
      RefundService.finalize!(order: refund.order, refund: refund, reason: refund.reason,
                              admin: refund.processed_by, return_request: refund.return_request)
    when "NOT_FOUND", "CANCELLED", "FAILED"
      refund.update!(status: "failed", gateway_response: data)
      AlertService.notify(title: "Refund #{refund.refund_number} did not go through (#{refund.order.order_number})",
                          message: "Cashfree reports: #{status}. The amount is available to refund again.", severity: "critical")
    else
      retry_later(refund, attempt)
    end
  rescue CashfreeService::Error, Net::OpenTimeout, Net::ReadTimeout, HTTParty::Error
    retry_later(refund, attempt) if refund
  end

  private

  def retry_later(refund, attempt)
    if attempt < MAX_CHECKS
      self.class.set(wait: (attempt * 5).minutes).perform_later(refund.id, attempt + 1)
    else
      AlertService.notify(title: "Refund #{refund.refund_number} is still unconfirmed",
                          message: "Please check it in the Cashfree dashboard for order #{refund.order.order_number}.",
                          severity: "critical")
    end
  end
end
