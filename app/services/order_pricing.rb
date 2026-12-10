# Single source of truth for order money maths (cart preview, checkout, invoices).
#
# GST rules applied:
# * Discounts shown on the invoice reduce the taxable value (CGST Act s.15(3)(a)), so
#   coupon and automatic discounts are allocated to lines BEFORE tax is calculated.
# * For tax-inclusive prices the GST is extracted from the discounted price; for
#   tax-exclusive prices GST is added on top of the discounted price.
# * The delivery charge is part of a composite supply and is taxed at the rate of the
#   principal supply (the highest item rate). The fee shown to the customer is treated
#   as GST-inclusive, so the customer pays exactly the advertised fee.
# * Intra-state (seller state == place of supply) => CGST + SGST, otherwise IGST.
class OrderPricing
  Line = Struct.new(
    :item, :product, :variant, :quantity, :unit_price, :gross, :coupon_discount, :auto_discount,
    :taxable_value, :tax_rate, :tax_amount, :cgst_amount, :sgst_amount, :igst_amount,
    :paid_amount, :tax_inclusive, :hsn_code, keyword_init: true
  ) do
    def discount
      coupon_discount + auto_discount
    end
  end

  class PricingError < StandardError; end

  attr_reader :lines, :shipping, :settings, :offer

  # items: cart items (respond to product, variant, qty) or order items (quantity/active_quantity)
  def initialize(items:, shipping_address:, offer: nil, account: nil, settings: BusinessSetting.current, shipping_fee: nil)
    @items = Array(items)
    @shipping_address = shipping_address
    @offer = offer
    @account = account
    @settings = settings
    @shipping_fee_override = shipping_fee
    calculate!
  end

  def seller_state_code
    @seller_state_code ||= GstStateCodes.code_for(settings.state)
  end

  def place_of_supply_code
    @shipping_address&.state_code.presence || GstStateCodes.code_for(@shipping_address&.state) || seller_state_code
  end

  def intra_state?
    seller_state_code.present? && seller_state_code == place_of_supply_code
  end

  def gst_type
    intra_state? ? "cgst_sgst" : "igst"
  end

  def subtotal
    sum(:gross)
  end

  def coupon_discount
    sum(:coupon_discount)
  end

  def automatic_discount
    sum(:auto_discount)
  end

  def items_taxable
    sum(:taxable_value)
  end

  def taxable_amount
    (items_taxable + shipping[:taxable_value]).round(2)
  end

  def tax_amount
    (sum(:tax_amount) + shipping[:tax_amount]).round(2)
  end

  def cgst_amount
    (sum(:cgst_amount) + shipping[:cgst_amount]).round(2)
  end

  def sgst_amount
    (sum(:sgst_amount) + shipping[:sgst_amount]).round(2)
  end

  def igst_amount
    (sum(:igst_amount) + shipping[:igst_amount]).round(2)
  end

  def total
    (sum(:paid_amount) + shipping[:fee]).round(2)
  end

  def line_for(item)
    lines.find { |l| l.item.equal?(item) }
  end

  def order_attributes
    {
      subtotal: subtotal,
      discount_amount: coupon_discount,
      automatic_discount_amount: automatic_discount,
      taxable_amount: taxable_amount,
      tax_amount: tax_amount,
      cgst_amount: cgst_amount,
      sgst_amount: sgst_amount,
      igst_amount: igst_amount,
      gst_type: gst_type,
      place_of_supply: GstStateCodes.name_for(place_of_supply_code) || @shipping_address&.state,
      place_of_supply_code: place_of_supply_code,
      seller_state: settings.state,
      shipping_amount: shipping[:fee],
      shipping_taxable_value: shipping[:taxable_value],
      shipping_tax_amount: shipping[:tax_amount],
      shipping_tax_rate: shipping[:tax_rate],
      total_amount: total
    }
  end

  def summary
    {
      subtotal: subtotal.to_f,
      discount_amount: coupon_discount.to_f,
      automatic_discount_amount: automatic_discount.to_f,
      taxable_amount: taxable_amount.to_f,
      tax_amount: tax_amount.to_f,
      cgst_amount: cgst_amount.to_f,
      sgst_amount: sgst_amount.to_f,
      igst_amount: igst_amount.to_f,
      gst_type: gst_type,
      place_of_supply: GstStateCodes.name_for(place_of_supply_code),
      shipping_amount: shipping[:fee].to_f,
      shipping_tax_amount: shipping[:tax_amount].to_f,
      free_shipping_threshold: settings.free_shipping_threshold.to_f,
      amount_to_free_shipping: [settings.free_shipping_threshold.to_d - subtotal, 0.to_d].max.to_f,
      total_amount: total.to_f,
      offer_code: offer&.code
    }
  end

  private

  def sum(attr)
    lines.sum(0.to_d) { |l| l.public_send(attr) }.round(2)
  end

  def quantity_of(item)
    if item.respond_to?(:active_quantity) then item.active_quantity.to_i
    elsif item.respond_to?(:qty) then item.qty.to_i
    else item.quantity.to_i
    end
  end

  def unit_price_of(item)
    price = item.respond_to?(:unit_price) && item.unit_price.present? ? item.unit_price : item.variant&.price
    price.to_d
  end

  def calculate!
    @lines = @items.map do |item|
      product = item.product
      raise PricingError, "#{product&.name || 'An item'} is missing its HSN code" if product && product.hsn_code.blank?

      qty = quantity_of(item)
      unit = unit_price_of(item)
      Line.new(
        item: item, product: product, variant: item.variant, quantity: qty, unit_price: unit,
        gross: (unit * qty).round(2), coupon_discount: 0.to_d, auto_discount: 0.to_d,
        tax_rate: (item.respond_to?(:tax_rate) && item.is_a?(OrderItem) ? item.tax_rate : product&.tax_rate).to_d,
        tax_inclusive: item.is_a?(OrderItem) ? item.tax_inclusive : product&.tax_inclusive?,
        hsn_code: (item.respond_to?(:hsn_code) && item.hsn_code.presence) || product&.hsn_code
      )
    end

    allocate_coupon!
    allocate_automatic!
    @lines.each { |line| apply_tax!(line) }
    @shipping = calculate_shipping
  end

  def allocate_coupon!
    return unless @offer

    gross_total = @lines.sum(0.to_d, &:gross)
    return unless @offer.valid_for?(@account, gross_total, cart_items: cart_like_items)

    discount = @offer.apply_discount(gross_total, cart_items: cart_like_items)
    eligible = eligible_lines_for_offer
    allocate!(discount, eligible, :coupon_discount)
  end

  def allocate_automatic!
    return if coupon_discount.positive? && @offer && !@offer.stackable?

    best = nil
    best_amount = 0.to_d
    AutomaticDiscount.currently_active.each do |ad|
      amount = ad.compute_discount_for(cart_like_items)
      if amount > best_amount
        best = ad
        best_amount = amount
      end
    end
    return unless best

    eligible_items = best.eligible_items_for(cart_like_items)
    eligible = @lines.select { |l| eligible_items.any? { |i| i.equal?(l.item) } }
    remaining = eligible.sum(0.to_d) { |l| l.gross - l.coupon_discount }
    allocate!([best_amount, remaining].min, eligible, :auto_discount)
  end

  # Spread an amount across lines in proportion to what is still payable on each line;
  # the rounding remainder goes to the largest line so the parts add up exactly.
  def allocate!(amount, lines, attr)
    amount = amount.to_d.round(2)
    return if amount <= 0 || lines.empty?

    bases = lines.map { |l| [l.gross - l.coupon_discount - l.auto_discount, 0.to_d].max }
    base_total = bases.sum
    return if base_total <= 0

    amount = [amount, base_total].min
    shares = bases.map { |b| (amount * b / base_total).round(2) }
    diff = amount - shares.sum
    shares[bases.index(bases.max)] += diff

    lines.each_with_index do |line, idx|
      line.public_send("#{attr}=", line.public_send(attr) + shares[idx])
    end
  end

  def apply_tax!(line)
    net = [line.gross - line.discount, 0.to_d].max
    rate = line.tax_rate
    if rate <= 0
      line.taxable_value = net
      line.tax_amount = 0.to_d
    elsif line.tax_inclusive
      line.taxable_value = (net / (1 + rate / 100)).round(2)
      line.tax_amount = (net - line.taxable_value).round(2)
    else
      line.taxable_value = net
      line.tax_amount = (net * rate / 100).round(2)
    end
    split_tax!(line, line.tax_amount)
    line.paid_amount = (line.taxable_value + line.tax_amount).round(2)
  end

  def split_tax!(target, tax)
    if intra_state?
      target.cgst_amount = (tax / 2).round(2)
      target.sgst_amount = (tax - target.cgst_amount).round(2)
      target.igst_amount = 0.to_d
    else
      target.cgst_amount = 0.to_d
      target.sgst_amount = 0.to_d
      target.igst_amount = tax
    end
  end

  def calculate_shipping
    fee = @shipping_fee_override.nil? ? shipping_fee : @shipping_fee_override.to_d
    rate = @lines.map(&:tax_rate).max.to_d
    taxable = rate.positive? ? (fee / (1 + rate / 100)).round(2) : fee
    tax = (fee - taxable).round(2)
    holder = Struct.new(:cgst_amount, :sgst_amount, :igst_amount).new
    split_tax!(holder, tax)
    { fee: fee.round(2), taxable_value: taxable, tax_amount: tax, tax_rate: rate,
      cgst_amount: holder.cgst_amount, sgst_amount: holder.sgst_amount, igst_amount: holder.igst_amount }
  end

  def shipping_fee
    return 0.to_d if @lines.empty?
    return 0.to_d if subtotal >= settings.free_shipping_threshold.to_d

    if @shipping_address&.pincode.present?
      pin = ServiceablePincode.find_by(pincode: @shipping_address.pincode)
      return pin.shipping_charge_override.to_d if pin&.shipping_charge_override.present?
    end
    settings.default_shipping_fee.to_d
  end

  def cart_like_items
    @cart_like_items ||= @lines.map(&:item)
  end

  def eligible_lines_for_offer
    prod_ids = Array(@offer.applicable_product_ids).map(&:to_i)
    cat_ids = Array(@offer.applicable_category_ids).map(&:to_i)
    return @lines if prod_ids.empty? && cat_ids.empty?

    @lines.select do |l|
      (prod_ids.any? && prod_ids.include?(l.product&.id)) ||
        (cat_ids.any? && cat_ids.include?(l.product&.subcategory&.category_id))
    end
  end
end
