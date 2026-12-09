class PincodeServiceabilityService
  def self.check(pincode:, product: nil, cod: false, weight: 0.5)
    clean_pin = pincode.to_s.strip
    unless clean_pin.match?(/\A[0-9]{6}\z/)
      return {
        valid: false,
        serviceable: false,
        pincode: clean_pin,
        error: "Please enter a valid 6-digit Indian pincode."
      }
    end

    settings = BusinessSetting.current
    processing_days = product&.processing_days || settings.default_processing_days

    cache_key = "serviceability/v2/#{clean_pin}/#{cod ? 'cod' : 'prepaid'}/#{weight.to_f.round(2)}"
    cached_courier = Rails.cache.fetch(cache_key, expires_in: 4.hours) do
      query_shiprocket_live(clean_pin: clean_pin, pickup_pin: settings.pincode, weight: weight, cod: cod)
    end

    record = ServiceablePincode.find_by(pincode: clean_pin)

    if record && !record.serviceable?
      return {
        valid: true,
        serviceable: false,
        cod_available: false,
        pincode: clean_pin,
        city: record.city,
        state: record.state,
        source: "configured_pincode",
        message: "Delivery is currently not available to pincode #{clean_pin}."
      }
    end

    if cached_courier && cached_courier[:available]
      min_days = cached_courier[:min_days]
      max_days = cached_courier[:max_days]
      est_min_date = add_business_days(Date.current, processing_days + cutoff_extra_day(settings) + min_days, settings.holidays)
      est_max_date = add_business_days(Date.current, processing_days + cutoff_extra_day(settings) + max_days, settings.holidays)
      shipping_fee = (record&.shipping_charge_override || settings.default_shipping_fee).to_f

      return {
        valid: true,
        serviceable: true,
        cod_available: record ? record.cod_available? : cached_courier[:cod_available],
        pincode: clean_pin,
        city: record&.city || cached_courier[:city],
        state: record&.state || cached_courier[:state],
        courier_name: cached_courier[:courier_name],
        courier_rate: cached_courier[:rate],
        min_days: processing_days + min_days,
        max_days: processing_days + max_days,
        estimated_delivery_from: est_min_date.iso8601,
        estimated_delivery_to: est_max_date.iso8601,
        estimated_delivery_label: format_delivery_window(est_min_date, est_max_date),
        shipping_charge_override: record&.shipping_charge_override&.to_f,
        applicable_shipping_fee: shipping_fee,
        free_shipping_threshold: settings.free_shipping_threshold.to_f,
        source: "shiprocket_live",
        is_live_courier_quote: true,
        message: "Estimated delivery by #{format_delivery_window(est_min_date, est_max_date)} via #{cached_courier[:courier_name]}"
      }
    end

    if cached_courier && cached_courier[:available] == false && record.nil?
      return {
        valid: true,
        serviceable: false,
        cod_available: false,
        pincode: clean_pin,
        source: "shiprocket_live",
        is_live_courier_quote: true,
        message: "Sorry, Shiprocket delivery is not currently available for pincode #{clean_pin}."
      }
    end

    if record
      est_min_date = add_business_days(Date.current, processing_days + cutoff_extra_day(settings) + record.min_delivery_days, settings.holidays)
      est_max_date = add_business_days(Date.current, processing_days + cutoff_extra_day(settings) + record.max_delivery_days, settings.holidays)
      shipping_fee = (record.shipping_charge_override || settings.default_shipping_fee).to_f

      return {
        valid: true,
        serviceable: true,
        cod_available: record.cod_available?,
        pincode: clean_pin,
        city: record.city,
        state: record.state,
        courier_name: record.courier_name.presence || "Shiprocket Standard",
        min_days: processing_days + record.min_delivery_days,
        max_days: processing_days + record.max_delivery_days,
        estimated_delivery_from: est_min_date.iso8601,
        estimated_delivery_to: est_max_date.iso8601,
        estimated_delivery_label: format_delivery_window(est_min_date, est_max_date),
        shipping_charge_override: record.shipping_charge_override&.to_f,
        applicable_shipping_fee: shipping_fee,
        free_shipping_threshold: settings.free_shipping_threshold.to_f,
        source: "configured_pincode",
        is_live_courier_quote: false,
        message: "Estimated delivery by #{format_delivery_window(est_min_date, est_max_date)} (configured estimate)"
      }
    end

    if ServiceablePincode.exists?
      return {
        valid: true,
        serviceable: false,
        cod_available: false,
        pincode: clean_pin,
        source: "configured_pincode",
        is_live_courier_quote: false,
        message: "Sorry, delivery is not currently serviceable for pincode #{clean_pin}."
      }
    end

    est_min_date = add_business_days(Date.current, processing_days + cutoff_extra_day(settings) + 3, settings.holidays)
    est_max_date = add_business_days(Date.current, processing_days + cutoff_extra_day(settings) + 6, settings.holidays)

    {
      valid: true,
      serviceable: true,
      cod_available: true,
      pincode: clean_pin,
      courier_name: "Shiprocket Courier Estimate",
      min_days: processing_days + 3,
      max_days: processing_days + 6,
      estimated_delivery_from: est_min_date.iso8601,
      estimated_delivery_to: est_max_date.iso8601,
      estimated_delivery_label: format_delivery_window(est_min_date, est_max_date),
      applicable_shipping_fee: settings.default_shipping_fee.to_f,
      free_shipping_threshold: settings.free_shipping_threshold.to_f,
      source: "standard_rule",
      is_live_courier_quote: false,
      message: "Estimated delivery by #{format_delivery_window(est_min_date, est_max_date)} (standard estimate; live Shiprocket quote unavailable)"
    }
  end

  def self.query_shiprocket_live(clean_pin:, pickup_pin:, weight:, cod:)
    return nil unless BusinessSetting.current.shiprocket_enabled?
    return nil if ENV["SHIPROCKET_EMAIL"].blank? || ENV["SHIPROCKET_PASSWORD"].blank?
    return nil if ENV["SHIPROCKET_MOCK"] == "true"
    return nil if pickup_pin.blank?

    service = ShiprocketService.new
    service.check_serviceability(
      pickup_pincode: pickup_pin,
      delivery_pincode: clean_pin,
      weight: weight,
      cod: cod
    )
  rescue => e
    Rails.logger.warn("[Serviceability] Shiprocket check skipped/failed for #{clean_pin}: #{e.message}")
    nil
  end

  def self.cutoff_extra_day(settings)
    now_ist = Time.current.in_time_zone("Asia/Kolkata")
    now_ist.hour >= settings.dispatch_cutoff_hour.to_i ? 1 : 0
  end

  def self.add_business_days(start_date, count, holidays = [])
    holiday_set = Array(holidays).map(&:to_s).to_set
    date = start_date
    added = 0
    while added < count
      date += 1.day
      next if date.sunday? || holiday_set.include?(date.iso8601)

      added += 1
    end
    date
  end

  def self.format_delivery_window(from_date, to_date)
    if from_date == to_date
      from_date.strftime("%a, %d %b")
    else
      "#{from_date.strftime('%d %b')} - #{to_date.strftime('%d %b')}"
    end
  end
end
