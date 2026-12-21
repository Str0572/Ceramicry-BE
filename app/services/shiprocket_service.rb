require "httparty"

class ShiprocketService
  include HTTParty
  base_uri "https://apiv2.shiprocket.in/v1/external"

  class Error < StandardError; end
  class TransientError < Error; end
  class RateLimitError < TransientError; end

  def initialize
    @email = ENV["SHIPROCKET_EMAIL"]
    @password = ENV["SHIPROCKET_PASSWORD"]
    @settings = BusinessSetting.current
    @pickup_location = @settings.effective_pickup_location
    raise Error, "Shiprocket integration is disabled" unless mock_mode? || @settings.shiprocket_enabled?
    raise Error, "Shiprocket credentials missing" if !mock_mode? && (@email.blank? || @password.blank?)
  end

  def mock_mode?
    ENV["SHIPROCKET_MOCK"] == "true" && !Rails.env.production?
  end

  def self.credentials_configured?
    ENV["SHIPROCKET_EMAIL"].present? && ENV["SHIPROCKET_PASSWORD"].present?
  end

  def auth_token(force_refresh: false)
    return "MOCK_TOKEN" if mock_mode?

    Rails.cache.delete("shiprocket/auth_token") if force_refresh
    Rails.cache.fetch("shiprocket/auth_token", expires_in: 6.hours) do
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      response = self.class.post(
        "/auth/login",
        headers: { "Content-Type" => "application/json" },
        body: { email: @email, password: @password }.to_json,
        timeout: 20
      )
      data = parse_response(response)
      log_integration(
        operation: "auth_login",
        endpoint: "/auth/login",
        method: "POST",
        status: response.code,
        success: response.success? && data["token"].present?,
        started: started,
        request_summary: { email: @email },
        response_summary: data,
        error_message: (response.success? && data["token"].present?) ? nil : (data["message"] || "Shiprocket auth failed")
      )
      raise Error, (data["message"] || "Shiprocket auth failed") unless response.success? && data["token"].present?

      data["token"]
    end
  end

  def authorized_headers(force_refresh: false)
    {
      "Content-Type" => "application/json",
      "Authorization" => "Bearer #{auth_token(force_refresh: force_refresh)}"
    }
  end

  def test_connection!
    token = auth_token(force_refresh: true)
    raise Error, "Unable to obtain Shiprocket auth token" if token.blank?

    pickup_pin = @settings.pincode
    serviceability = pickup_pin.present? ? check_serviceability(pickup_pincode: pickup_pin, delivery_pincode: pickup_pin, weight: 0.5, cod: false) : nil
    @settings.update_columns(shiprocket_last_synced_at: Time.current, shiprocket_last_error: nil)
    {
      connected: true,
      mock_mode: mock_mode?,
      pickup_location: @pickup_location,
      pickup_pincode: pickup_pin,
      sample_serviceability: serviceability
    }
  rescue => e
    @settings.update_columns(shiprocket_last_error: e.message)
    raise
  end

  def create_order_for(order)
    payload = build_order_payload(order)

    if mock_mode?
      fake_response = {
        "order_id" => rand(1_000_000..9_999_999),
        "shipment_id" => rand(100_000..999_999),
        "status" => "NEW",
        "status_code" => 1,
        "message" => "Mock order created successfully"
      }
      return [ fake_response, fake_response ]
    end

    data = perform_request(
      method: :post,
      path: "/orders/create/adhoc",
      operation: "create_order",
      body: payload,
      order: order,
      timeout: 30
    )
    [ data, data ]
  end

  def assign_courier(shipment_id, courier_id: nil, order: nil, shiprocket_shipment: nil)
    raise Error, "Shiprocket shipment_id is required" if shipment_id.blank?

    if mock_mode?
      return {
        "status_code" => 1,
        "awb_assign_status" => 1,
        "response" => {
          "data" => {
            "awb_code" => "MOCKAWB#{rand(1000..9999)}",
            "courier_company_id" => (courier_id.presence || 1).to_i,
            "courier_id" => courier_id.presence || "MOCK_COURIER",
            "courier_name" => "Mock Express"
          }
        }
      }
    end

    payload = { shipment_id: shipment_id.to_i }
    payload[:courier_id] = courier_id.to_i if courier_id.present?

    perform_request(
      method: :post,
      path: "/courier/assign/awb",
      operation: "assign_awb",
      body: payload,
      order: order,
      shiprocket_shipment: shiprocket_shipment,
      timeout: 30
    )
  end

  # Creates a reverse (customer -> warehouse) order for an approved return.
  def create_return_order_for(return_request)
    payload = build_return_payload(return_request)

    if mock_mode?
      return { "order_id" => rand(1_000_000..9_999_999), "shipment_id" => rand(100_000..999_999), "status" => "RETURN PENDING" }
    end

    perform_request(
      method: :post,
      path: "/orders/create/return",
      operation: "create_return_order",
      body: payload,
      order: return_request.order,
      timeout: 30
    )
  end

  def assign_return_courier(shipment_id, courier_id: nil, order: nil)
    raise Error, "Shiprocket shipment_id is required" if shipment_id.blank?

    if mock_mode?
      return { "response" => { "data" => { "awb_code" => "MOCKRET#{rand(1000..9999)}", "courier_name" => "Mock Express" } } }
    end

    payload = { shipment_id: shipment_id.to_i, is_return: 1 }
    payload[:courier_id] = courier_id.to_i if courier_id.present?
    perform_request(method: :post, path: "/courier/assign/awb", operation: "assign_return_awb", body: payload, order: order, timeout: 30)
  end

  def generate_pickup(shipment_ids, order: nil, shiprocket_shipment: nil)
    ids = Array(shipment_ids).map(&:to_i).reject(&:zero?)
    raise Error, "Shipment ID is required for pickup" if ids.empty?

    if mock_mode?
      return {
        "pickup_status" => 1,
        "response" => {
          "pickup_scheduled_date" => 1.day.from_now.strftime("%Y-%m-%d %H:%M:%S"),
          "pickup_token_number" => "MOCK-PKP-#{rand(1000..9999)}",
          "status" => 3,
          "data" => "Pickup is confirmed"
        }
      }
    end

    perform_request(
      method: :post,
      path: "/courier/generate/pickup",
      operation: "generate_pickup",
      body: { shipment_id: ids },
      order: order,
      shiprocket_shipment: shiprocket_shipment,
      timeout: 30
    )
  end

  def generate_label(shipment_ids, order: nil, shiprocket_shipment: nil)
    ids = Array(shipment_ids).map(&:to_i).reject(&:zero?)
    raise Error, "Shipment ID is required for label" if ids.empty?

    if mock_mode?
      return {
        "label_created" => 1,
        "label_url" => "https://s3-ap-southeast-1.amazonaws.com/kr-shipmultichannel-mum/mock-label-#{ids.first}.pdf"
      }
    end

    perform_request(
      method: :post,
      path: "/courier/generate/label",
      operation: "generate_label",
      body: { shipment_id: ids },
      order: order,
      shiprocket_shipment: shiprocket_shipment,
      timeout: 30
    )
  end

  def generate_manifest(shipment_ids, order: nil, shiprocket_shipment: nil)
    ids = Array(shipment_ids).map(&:to_i).reject(&:zero?)
    raise Error, "Shipment ID is required for manifest" if ids.empty?

    if mock_mode?
      return {
        "status" => 1,
        "manifest_url" => "https://s3-ap-southeast-1.amazonaws.com/kr-shipmultichannel-mum/mock-manifest-#{ids.first}.pdf"
      }
    end

    perform_request(
      method: :post,
      path: "/manifests/generate",
      operation: "generate_manifest",
      body: { shipment_id: ids },
      order: order,
      shiprocket_shipment: shiprocket_shipment,
      timeout: 30
    )
  end

  def print_invoice(sr_order_ids, order: nil, shiprocket_shipment: nil)
    ids = Array(sr_order_ids).map(&:to_i).reject(&:zero?)
    raise Error, "Shiprocket Order ID is required for invoice" if ids.empty?

    if mock_mode?
      return {
        "is_invoice_created" => true,
        "invoice_url" => "https://s3-ap-southeast-1.amazonaws.com/kr-shipmultichannel-mum/mock-invoice-#{ids.first}.pdf"
      }
    end

    perform_request(
      method: :post,
      path: "/orders/print/invoice",
      operation: "print_invoice",
      body: { ids: ids },
      order: order,
      shiprocket_shipment: shiprocket_shipment,
      timeout: 30
    )
  end

  def track_by_awb(awb_code, order: nil, shiprocket_shipment: nil)
    raise Error, "AWB code is required" if awb_code.blank?

    if mock_mode?
      return {
        "tracking_data" => {
          "track_url" => "https://track.shiprocket.in/tracking/#{awb_code}",
          "shipment_status" => "In Transit",
          "etd" => 2.days.from_now.strftime("%Y-%m-%d %H:%M:%S"),
          "shipment_track" => [
            {
              "awb_code" => awb_code,
              "current_status" => "In Transit",
              "etd" => 2.days.from_now.strftime("%Y-%m-%d %H:%M:%S")
            }
          ],
          "shipment_track_activities" => [
            {
              "date" => Time.current.strftime("%Y-%m-%d %H:%M:%S"),
              "status" => "IN TRANSIT",
              "activity" => "In Transit - Mock Scan",
              "location" => "Delhi Hub"
            }
          ]
        }
      }
    end

    perform_request(
      method: :get,
      path: "/courier/track/awb",
      operation: "track_by_awb",
      query: { awb: awb_code },
      order: order,
      shiprocket_shipment: shiprocket_shipment,
      timeout: 30
    )
  end

  def track_by_shipment_id(shipment_id, order: nil, shiprocket_shipment: nil)
    raise Error, "Shipment ID is required" if shipment_id.blank?

    perform_request(
      method: :get,
      path: "/courier/track/shipment",
      operation: "track_by_shipment_id",
      query: { shipment_id: shipment_id },
      order: order,
      shiprocket_shipment: shiprocket_shipment,
      timeout: 30
    )
  end

  def cancel_orders(sr_order_ids, order: nil, shiprocket_shipment: nil)
    ids = Array(sr_order_ids).map(&:to_i).reject(&:zero?)
    raise Error, "Shiprocket Order ID is required" if ids.empty?

    return { "status_code" => 200, "message" => "Mock order cancelled" } if mock_mode?

    perform_request(
      method: :post,
      path: "/orders/cancel",
      operation: "cancel_order",
      body: { ids: ids },
      order: order,
      shiprocket_shipment: shiprocket_shipment,
      timeout: 30
    )
  end

  def cancel_awbs(awbs, order: nil, shiprocket_shipment: nil)
    codes = Array(awbs).map(&:to_s).reject(&:blank?)
    raise Error, "AWB code is required" if codes.empty?

    return { "status_code" => 200, "message" => "Mock AWB cancelled" } if mock_mode?

    perform_request(
      method: :post,
      path: "/orders/cancel/shipment/awbs",
      operation: "cancel_awb",
      body: { awbs: codes },
      order: order,
      shiprocket_shipment: shiprocket_shipment,
      timeout: 30
    )
  end

  def submit_ndr_action(awb:, action:, comments: nil, deferred_date: nil, address: nil, phone: nil, order: nil, shiprocket_shipment: nil)
    raise Error, "AWB is required for NDR action" if awb.blank?
    raise Error, "Unsupported NDR action" unless %w[re-attempt return].include?(action.to_s)

    if mock_mode?
      return {
        "status" => true,
        "message" => "Mock NDR action '#{action}' submitted for #{awb}"
      }
    end

    payload = { awb: awb.to_s, action: action.to_s }
    payload[:comments] = comments.to_s if comments.present?
    payload[:deferred_date] = deferred_date.to_s if deferred_date.present?
    payload[:address1] = address.to_s if address.present?
    payload[:phone] = phone.to_s if phone.present?

    perform_request(
      method: :post,
      path: "/ndr/action",
      operation: "ndr_action",
      body: payload,
      order: order,
      shiprocket_shipment: shiprocket_shipment,
      timeout: 30
    )
  end

  def check_serviceability(pickup_pincode:, delivery_pincode:, weight: 0.5, cod: false, order_id: nil)
    return nil if mock_mode?

    query = {
      pickup_postcode: pickup_pincode.to_s,
      delivery_postcode: delivery_pincode.to_s,
      weight: [ weight.to_f, 0.5 ].max,
      cod: cod ? 1 : 0
    }
    query[:order_id] = order_id.to_i if order_id.present?

    data = perform_request(
      method: :get,
      path: "/courier/serviceability/",
      operation: "check_serviceability",
      query: query,
      timeout: 15,
      raise_on_error: false
    )
    return { available: false, couriers: [] } unless data.is_a?(Hash)

    raw_couriers = data.dig("data", "available_courier_companies") || []
    return { available: false, couriers: [] } if raw_couriers.empty?

    couriers = raw_couriers.map do |c|
      est_days = c["estimated_delivery_days"].to_i
      {
        courier_company_id: c["courier_company_id"] || c["id"],
        courier_name: c["courier_name"].presence || "Shiprocket Courier",
        rate: c["rate"]&.to_f,
        freight_charge: c["freight_charge"]&.to_f,
        cod_charges: c["cod_charges"]&.to_f,
        cod_available: c["cod"].to_i == 1,
        estimated_delivery_days: est_days.positive? ? est_days : nil,
        etd: c["etd"],
        rating: c["rating"]&.to_f,
        pickup_availability: c["pickup_availability"],
        city: c["city"],
        state: c["state"]
      }
    end.sort_by { |c| [ c[:estimated_delivery_days] || 99, c[:rate] || 99_999 ] }

    best = couriers.first
    est_days = [ best[:estimated_delivery_days].to_i, 1 ].max
    {
      available: true,
      courier_company_id: best[:courier_company_id],
      courier_name: best[:courier_name],
      rate: best[:rate],
      cod_available: best[:cod_available],
      min_days: [ est_days - 1, 1 ].max,
      max_days: est_days + 1,
      etd: best[:etd],
      city: best[:city],
      state: best[:state],
      couriers: couriers
    }
  end

  private

  def perform_request(method:, path:, operation:, query: nil, body: nil, order: nil, shiprocket_shipment: nil, timeout: 30, raise_on_error: true)
    retried_auth = false

    begin
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      options = {
        headers: authorized_headers(force_refresh: retried_auth),
        timeout: timeout
      }
      options[:query] = query if query.present?
      options[:body] = body.to_json if body.present?

      response = self.class.public_send(method, path, options)
      data = parse_response(response)

      if response.code == 401 && !retried_auth
        retried_auth = true
        raise RetryAuthSignal
      end

      if response.code == 429
        log_integration(
          operation: operation, endpoint: path, method: method.to_s.upcase, status: response.code,
          success: false, started: started, order: order, shiprocket_shipment: shiprocket_shipment,
          request_summary: body || query || {}, response_summary: data, error_message: "Shiprocket rate limit (429)"
        )
        raise RateLimitError, "Shiprocket API rate limit exceeded. Please retry." if raise_on_error
        return nil
      end

      ok = response.success?
      err_msg = ok ? nil : extract_error_message(data, "Shiprocket #{operation} failed (HTTP #{response.code})")
      log_integration(
        operation: operation, endpoint: path, method: method.to_s.upcase, status: response.code,
        success: ok, started: started, order: order, shiprocket_shipment: shiprocket_shipment,
        request_summary: body || query || {}, response_summary: data, error_message: err_msg
      )

      if ok
        @settings.update_columns(shiprocket_last_synced_at: Time.current, shiprocket_last_error: nil)
        return data
      end

      @settings.update_columns(shiprocket_last_error: err_msg)
      raise Error, err_msg if raise_on_error
      nil
    rescue RetryAuthSignal
      retry
    rescue Net::ReadTimeout, Net::OpenTimeout, Errno::ECONNREFUSED, SocketError => e
      @settings.update_columns(shiprocket_last_error: e.message)
      log_integration(
        operation: operation, endpoint: path, method: method.to_s.upcase, status: nil,
        success: false, started: started, order: order, shiprocket_shipment: shiprocket_shipment,
        request_summary: body || query || {}, response_summary: {}, error_message: e.message
      )
      raise TransientError, "Shiprocket network error: #{e.message}" if raise_on_error
      nil
    end
  end

  class RetryAuthSignal < StandardError; end

  def parse_response(response)
    parsed = response.parsed_response
    parsed.is_a?(Hash) ? parsed : { "raw" => parsed.to_s }
  rescue StandardError
    { "raw" => response.body.to_s.truncate(500) }
  end

  def extract_error_message(data, fallback)
    return fallback unless data.is_a?(Hash)

    if data["errors"].is_a?(Hash)
      flat = data["errors"].values.flatten.compact.join(", ")
      return flat if flat.present?
    elsif data["errors"].is_a?(Array)
      flat = data["errors"].compact.join(", ")
      return flat if flat.present?
    end

    data["message"].presence || data.dig("response", "data", "awb_assign_error").presence || fallback
  end

  def log_integration(operation:, endpoint:, method:, status:, success:, started:, request_summary:, response_summary:, error_message:, order: nil, shiprocket_shipment: nil)
    elapsed = started ? ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round : nil
    ShiprocketIntegrationLog.create!(
      order: order,
      shiprocket_shipment: shiprocket_shipment,
      operation: operation,
      endpoint: endpoint,
      http_method: method,
      http_status: status,
      success: success,
      duration_ms: elapsed,
      error_message: error_message&.truncate(1000),
      request_summary: ShiprocketIntegrationLog.sanitize_payload(request_summary || {}),
      response_summary: ShiprocketIntegrationLog.sanitize_payload(response_summary || {})
    )
  rescue => e
    Rails.logger.warn("[ShiprocketIntegrationLog] failed: #{e.message}")
  end

  def build_order_payload(order)
    shipping = order.shipping_address
    raise Error, "Order shipping address is missing" unless shipping
    raise Error, "Destination pincode is invalid" unless shipping.pincode.to_s.match?(/\A[0-9]{6}\z/)

    account = order.account
    items = order.order_items.includes(:product, :variant).select { |oi| oi.active_quantity.positive? }
    raise Error, "Order has no active items to ship" if items.empty?

    payment_method = order.cash_on_delivery? ? "COD" : "Prepaid"

    def_w = (@settings.shiprocket_default_weight.presence || ENV.fetch("SHIPROCKET_DEFAULT_WEIGHT", 0.5)).to_f
    def_l = (@settings.shiprocket_default_length.presence || ENV.fetch("SHIPROCKET_DEFAULT_LENGTH", 10)).to_f
    def_b = (@settings.shiprocket_default_breadth.presence || ENV.fetch("SHIPROCKET_DEFAULT_BREADTH", 10)).to_f
    def_h = (@settings.shiprocket_default_height.presence || ENV.fetch("SHIPROCKET_DEFAULT_HEIGHT", 10)).to_f

    total_weight = items.sum { |item| (item.variant&.weight.presence || def_w).to_f * item.active_quantity }
    max_length = items.map { |i| (i.variant&.length.presence || def_l).to_f }.max || def_l
    max_breadth = items.map { |i| (i.variant&.breadth.presence || def_b).to_f }.max || def_b
    total_height = items.sum { |i| (i.variant&.height.presence || def_h).to_f * i.active_quantity }

    {
      order_id: order.order_number,
      order_date: order.created_at.strftime("%Y-%m-%d %H:%M"),
      pickup_location: @pickup_location,
      channel_id: "",
      comment: order.notes.to_s,
      billing_customer_name: order.billing_address&.name || shipping.name,
      billing_last_name: "",
      billing_address: order.billing_address&.address_line1 || shipping.address_line1,
      billing_address_2: (order.billing_address&.address_line2 || shipping.address_line2).to_s,
      billing_city: order.billing_address&.city || shipping.city,
      billing_pincode: order.billing_address&.pincode || shipping.pincode,
      billing_state: order.billing_address&.state || shipping.state,
      billing_country: order.billing_address&.country || shipping.country,
      billing_email: account.email,
      billing_phone: order.billing_address&.phone || shipping.phone,
      shipping_customer_name: shipping.name,
      shipping_last_name: "",
      shipping_address: shipping.address_line1,
      shipping_address_2: shipping.address_line2.to_s,
      shipping_city: shipping.city,
      shipping_pincode: shipping.pincode,
      shipping_state: shipping.state,
      shipping_country: shipping.country,
      shipping_email: account.email,
      shipping_phone: shipping.phone,
      shipping_is_billing: order.billing_address_id == order.shipping_address_id,
      # selling_price is the per-unit amount the customer actually pays (after discounts, incl. GST),
      # so sub_total + shipping always equals the order total and COD collection is exact.
      order_items: items.map do |item|
        {
          name: item.product_name || item.product.name,
          sku: item.variant&.sku || item.product.sku,
          units: item.active_quantity,
          selling_price: per_unit_paid(item).to_f,
          discount: 0,
          tax: item.tax_rate.to_f,
          hsn: item.hsn_code.presence || item.product&.hsn_code
        }
      end,
      payment_method: payment_method,
      shipping_charges: order.shipping_amount.to_f,
      total_discount: 0,
      sub_total: items.sum { |item| per_unit_paid(item) * item.active_quantity }.round(2).to_f,
      length: [ max_length, 0.5 ].max,
      breadth: [ max_breadth, 0.5 ].max,
      height: [ total_height, 0.5 ].max,
      weight: [ total_weight, 0.1 ].max
    }
  end

  def build_return_payload(return_request)
    order = return_request.order
    from = order.shipping_address
    raise Error, "Order shipping address is missing" unless from
    raise Error, "Pickup pincode is invalid" unless from.pincode.to_s.match?(/\A[0-9]{6}\z/)

    lines = return_request.return_items.includes(order_item: [ :product, :variant ]).to_a
    raise Error, "Return has no items" if lines.empty?

    def_w = (@settings.shiprocket_default_weight.presence || ENV.fetch("SHIPROCKET_DEFAULT_WEIGHT", 0.5)).to_f
    def_l = (@settings.shiprocket_default_length.presence || ENV.fetch("SHIPROCKET_DEFAULT_LENGTH", 10)).to_f
    def_b = (@settings.shiprocket_default_breadth.presence || ENV.fetch("SHIPROCKET_DEFAULT_BREADTH", 10)).to_f
    def_h = (@settings.shiprocket_default_height.presence || ENV.fetch("SHIPROCKET_DEFAULT_HEIGHT", 10)).to_f
    variant = ->(li) { li.order_item.variant }

    warehouse = @settings
    warehouse_city = ENV["SHIPROCKET_WAREHOUSE_CITY"].presence || warehouse.try(:city).presence
    raise Error, "Warehouse city is not configured (set SHIPROCKET_WAREHOUSE_CITY)" if warehouse_city.blank? && !mock_mode?

    {
      order_id: return_request.return_number,
      order_date: Time.current.strftime("%Y-%m-%d"),
      channel_id: "",
      pickup_customer_name: from.name,
      pickup_last_name: "",
      pickup_address: from.address_line1,
      pickup_address_2: from.address_line2.to_s,
      pickup_city: from.city,
      pickup_state: from.state,
      pickup_country: from.country,
      pickup_pincode: from.pincode,
      pickup_email: order.account.email,
      pickup_phone: from.phone,
      shipping_customer_name: warehouse.business_name.presence || "Warehouse",
      shipping_last_name: "",
      shipping_address: warehouse.address.to_s,
      shipping_address_2: "",
      shipping_city: warehouse_city.to_s,
      shipping_country: "India",
      shipping_pincode: warehouse.pincode,
      shipping_state: warehouse.state.to_s,
      shipping_email: ENV["SHIPROCKET_EMAIL"].to_s,
      shipping_phone: warehouse.support_phone.to_s.gsub(/\D/, "").last(10),
      order_items: lines.map do |li|
        oi = li.order_item
        { name: oi.product_name || oi.product.name, sku: variant.call(li)&.sku || oi.product.sku, units: li.quantity,
          selling_price: per_unit_paid(oi).to_f, discount: 0, hsn: oi.hsn_code.presence || oi.product&.hsn_code }
      end,
      payment_method: "PREPAID",
      total_discount: 0,
      sub_total: lines.sum { |li| per_unit_paid(li.order_item) * li.quantity }.round(2).to_f,
      length: [ lines.map { |li| (variant.call(li)&.length.presence || def_l).to_f }.max || def_l, 0.5 ].max,
      breadth: [ lines.map { |li| (variant.call(li)&.breadth.presence || def_b).to_f }.max || def_b, 0.5 ].max,
      height: [ lines.sum { |li| (variant.call(li)&.height.presence || def_h).to_f * li.quantity }, 0.5 ].max,
      weight: [ lines.sum { |li| (variant.call(li)&.weight.presence || def_w).to_f * li.quantity }, 0.1 ].max
    }
  end

  private

  def per_unit_paid(item)
    return item.unit_price.to_d if item.quantity.to_i <= 0 || item.paid_amount.to_d.zero?

    (item.paid_amount.to_d / item.quantity.to_d).round(2)
  end
end
