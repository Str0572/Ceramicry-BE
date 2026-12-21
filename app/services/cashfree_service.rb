require "httparty"
require "openssl"
require "base64"

class CashfreeService
  include HTTParty

  class Error < StandardError; end

  API_VERSION = "2023-08-01".freeze

  def initialize
    @app_id = ENV["CASHFREE_APP_ID"]
    @secret_key = ENV["CASHFREE_SECRET_KEY"]
    env = (ENV["CASHFREE_ENV"] || "sandbox").to_s.downcase
    @base = ENV["CASHFREE_BASE"].presence || (env == "production" ? "https://api.cashfree.com/pg" : "https://sandbox.cashfree.com/pg")

    self.class.base_uri @base
    raise Error, "Cashfree credentials missing" if @app_id.blank? || @secret_key.blank?
  end

  def get_or_create_order(order:, return_url:)
    existing = verify_payment(order.order_number)
    if existing.is_a?(Hash) && existing["order_status"].to_s.upcase == "ACTIVE" && existing["payment_session_id"].present?
      return existing
    end

    create_order(order: order, return_url: return_url)
  end

  def create_order(order:, return_url:)
    total_amount = order.total_amount.to_f.round(2)
    # The delivery address phone is mandatory and validated, so no placeholder number is ever sent.
    customer_phone = [ order.shipping_address&.phone, order.billing_address&.phone, order.account&.mobile ]
                     .map { |p| p.to_s.gsub(/\D/, "").last(10) }
                     .find { |p| p.length == 10 }
    raise Error, "A valid 10-digit phone number is required for online payment" if customer_phone.blank?

    payload = {
      order_id: order.order_number,
      order_amount: total_amount,
      order_currency: "INR",
      customer_details: {
        customer_id: order.account_id.to_s,
        customer_name: order.shipping_address&.name.presence || order.account&.full_name || "Customer",
        customer_email: order.account&.email,
        customer_phone: customer_phone
      },
      order_meta: {
        return_url: return_url
      }
    }

    response = self.class.post("/orders", body: payload.to_json, headers: default_headers, timeout: 20)
    data = response.parsed_response
    unless response.success?
      raise Error, (data.is_a?(Hash) ? (data["message"] || "Cashfree order creation failed") : "Cashfree order creation failed")
    end

    unless data["payment_session_id"].present?
      raise Error, "Cashfree did not return payment_session_id"
    end

    data
  end

  def verify_payment(order_number)
    response = self.class.get("/orders/#{order_number}", headers: default_headers, timeout: 20)
    response.parsed_response
  end

  def create_refund(order_number:, refund_id:, amount:, note: "Order refund")
    payload = {
      refund_amount: amount.to_f.round(2),
      refund_id: refund_id.to_s,
      refund_note: note.to_s.truncate(100)
    }

    response = self.class.post(
      "/orders/#{order_number}/refunds",
      body: payload.to_json,
      headers: default_headers,
      timeout: 20
    )
    data = response.parsed_response
    unless response.success?
      raise Error, (data.is_a?(Hash) ? (data["message"] || "Cashfree refund request failed") : "Cashfree refund request failed")
    end

    data
  end

  # Used to settle a refund whose creation request timed out: did Cashfree get it or not?
  def get_refund(order_number:, refund_id:)
    response = self.class.get("/orders/#{order_number}/refunds/#{refund_id}", headers: default_headers, timeout: 20)
    return { "refund_status" => "NOT_FOUND" } if response.code == 404

    data = response.parsed_response
    raise Error, "Cashfree refund lookup failed (HTTP #{response.code})" unless response.success? && data.is_a?(Hash)

    data
  end

  def verify_signature(signature:, payload:, timestamp: nil)
    return false if signature.blank? || payload.blank?

    signed_data = timestamp.present? ? "#{timestamp}#{payload}" : payload
    digest = OpenSSL::HMAC.digest("sha256", @secret_key, signed_data)
    base64_signature = Base64.strict_encode64(digest)
    ActiveSupport::SecurityUtils.secure_compare(base64_signature, signature)
  rescue ArgumentError
    false
  end

  private

  def default_headers
    {
      "Content-Type" => "application/json",
      "x-client-id" => @app_id,
      "x-client-secret" => @secret_key,
      "x-api-version" => API_VERSION
    }
  end
end
