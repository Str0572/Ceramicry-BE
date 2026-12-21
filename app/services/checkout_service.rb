require "digest"

class CheckoutService
  include ActiveModel::Model
  include ActiveModel::Attributes

  # Errors whose message is safe to show to the customer.
  class CheckoutError < StandardError
    attr_reader :code

    def initialize(message, code: "checkout_failed")
      super(message)
      @code = code
    end
  end

  ORDER_NUMBER_ATTEMPTS = 5

  attribute :account_id, :integer
  attribute :shipping_address_id, :integer
  attribute :billing_address_id, :integer
  attribute :payment_method, :string
  attribute :notes, :string
  attribute :offer_code, :string
  attribute :marketing_campaign_id, :integer
  attribute :idempotency_key, :string

  validates :account_id, :shipping_address_id, :billing_address_id, presence: true
  validates :payment_method, inclusion: { in: Order.payment_methods.keys }
  validates :notes, length: { maximum: 500 }, allow_blank: true
  validate :validate_entities_and_stock

  attr_reader :order, :error_code

  def initialize(attributes = {})
    super
    self.payment_method = payment_method.presence || "cash_on_delivery"
    @account = Account.find_by(id: account_id) if account_id.present?
    @shipping_address = @account&.addresses&.find_by(id: shipping_address_id) if shipping_address_id.present?
    @billing_address = @account&.addresses&.find_by(id: billing_address_id) if billing_address_id.present?
    code = offer_code.presence || @account&.cart&.offer_code
    @offer = Offer.find_by(code: code.to_s.strip.upcase) if code.present?
  end

  def self.cart_signature(account:, shipping_address_id:, billing_address_id:, offer_code:)
    items = account.cart&.cart_items&.order(:variant_id)&.pluck(:variant_id, :qty) || []
    Digest::SHA256.hexdigest([ items, shipping_address_id.to_i, billing_address_id.to_i, offer_code.to_s.upcase ].to_json)
  end

  def pricing
    @pricing ||= OrderPricing.new(items: cart_items, shipping_address: @shipping_address, offer: @offer, account: @account)
  end

  def preview_summary
    return nil unless valid?

    pricing.summary.merge(
      items: cart_items,
      estimated_delivery: estimated_delivery&.to_date,
      estimated_delivery_label: serviceability[:estimated_delivery_label],
      cod_available: cod_available?
    )
  rescue OrderPricing::PricingError => e
    errors.add(:base, e.message)
    nil
  end

  def call
    # A retried request (double click, flaky network) returns the order it already created.
    if idempotency_key.present? && @account && (existing = @account.orders.find_by(checkout_idempotency_key: idempotency_key))
      @order = existing
      @replayed = true
      return @order
    end

    return false unless valid?

    ActiveRecord::Base.transaction do
      @account.cart.lock!
      items = @account.cart.cart_items.includes(:variant, product: { subcategory: :category }).to_a
      raise CheckoutError.new("Your cart is empty", code: "cart_empty") if items.empty?

      locked_variants = Variant.lock.where(id: items.filter_map(&:variant_id).uniq.sort).index_by(&:id)
      items.each do |cart_item|
        variant = locked_variants[cart_item.variant_id]
        product = cart_item.product
        if variant.nil? || variant.deleted? || product.nil? || product.deleted? || !product.active?
          raise CheckoutError.new("#{product&.name || 'An item'} is no longer available", code: "item_unavailable")
        end
        if variant.available_quantity < cart_item.qty
          raise CheckoutError.new("Only #{variant.available_quantity} unit(s) of #{product.name} are available", code: "insufficient_stock")
        end
      end

      @offer&.lock!
      if @offer && (reason = @offer.rejection_reason(@account, items.sum { |i| i.variant.price.to_d * i.qty }, cart_items: items))
        raise CheckoutError.new(reason, code: "coupon_not_applicable")
      end

      calc = OrderPricing.new(items: items, shipping_address: @shipping_address, offer: @offer, account: @account)
      @order = create_order!(calc)

      OfferUsage.create!(offer: @offer, account: @account, order: @order, used_at: Time.current) if @offer && calc.coupon_discount.positive?

      items.each do |cart_item|
        line = calc.line_for(cart_item)
        variant = locked_variants[cart_item.variant_id]
        OrderItem.create!(
          order: @order,
          product: cart_item.product,
          variant: variant,
          quantity: cart_item.qty,
          unit_price: line.unit_price,
          total_price: line.gross,
          tax_rate: line.tax_rate,
          tax_inclusive: line.tax_inclusive,
          hsn_code: line.hsn_code,
          discount_amount: line.discount,
          taxable_value: line.taxable_value,
          tax_amount: line.tax_amount,
          cgst_amount: line.cgst_amount,
          sgst_amount: line.sgst_amount,
          igst_amount: line.igst_amount,
          paid_amount: line.paid_amount,
          unit_cost: variant.cost_price
        )
      end

      if online_payment? && @order.total_amount.positive?
        # Stock is held for 15 minutes; the cart stays intact until payment is confirmed.
        InventoryReservationService.reserve_for_order!(account: @account, order: @order, items: items)
        PaymentLedgerService.record_initiated!(order: @order, gateway: "cashfree", idempotency_key: "init_#{@order.order_number}")
      else
        InventoryService.deduct_for_order!(order: @order, items: items, actor: @account)
        CodCollection.create!(order: @order, expected_amount: @order.total_amount, status: "pending") if cash_on_delivery?
        clear_cart!
      end

      @account.update_column(:last_order_at, Time.current)
      AbandonedCartEvent.where(cart_id: @account.cart.id, status: %w[detected reminded])
                        .update_all(status: "recovered", recovered_at: Time.current, recovered_order_id: @order.id)
    end

    notify_order_placed
    @order
  rescue CheckoutError => e
    fail_with(e.message, e.code)
  rescue InventoryReservationService::InsufficientStockError, InventoryService::InsufficientStockError => e
    fail_with(e.message, "insufficient_stock")
  rescue OrderPricing::PricingError => e
    fail_with(e.message, "pricing_error")
  rescue ActiveRecord::RecordInvalid => e
    Rails.logger.error("[Checkout] validation failed: #{e.record.class} #{e.record.errors.full_messages.join(', ')}")
    fail_with("We could not place your order. Please review your cart and try again.", "order_invalid")
  rescue StandardError => e
    Rails.logger.error("[Checkout] #{e.class}: #{e.message}\n#{e.backtrace&.first(6)&.join("\n")}")
    Sentry.capture_exception(e) if defined?(Sentry) && Sentry.initialized?
    fail_with("We could not place your order right now. Please try again in a moment.", "checkout_failed")
  end

  def replayed?
    !!@replayed
  end

  private

  def online_payment?
    payment_method == "online_payment"
  end

  def cash_on_delivery?
    payment_method == "cash_on_delivery"
  end

  def fail_with(message, code)
    @order = nil
    @error_code = code
    errors.add(:base, message)
    false
  end

  def create_order!(calc)
    attempts = 0
    begin
      attempts += 1
      Order.transaction(requires_new: true) do
        Order.create!(
          calc.order_attributes.merge(
            account: @account,
            shipping_address: @shipping_address,
            billing_address: @billing_address,
            buyer_gstin: @billing_address.gstin,
            buyer_legal_name: @billing_address.company_name,
            payment_method: payment_method,
            status: online_payment? ? "pending_payment" : "pending",
            notes: notes,
            offer: calc.coupon_discount.positive? ? @offer : nil,
            marketing_campaign_id: valid_campaign_id,
            checkout_idempotency_key: idempotency_key.presence,
            cart_signature: self.class.cart_signature(account: @account, shipping_address_id: shipping_address_id,
                                                      billing_address_id: billing_address_id, offer_code: @offer&.code),
            estimated_delivery: estimated_delivery
          )
        )
      end
    rescue ActiveRecord::RecordNotUnique => e
      raise if e.message.include?("idempotency") || attempts >= ORDER_NUMBER_ATTEMPTS

      retry
    end
  end

  def clear_cart!
    @account.cart.cart_items.delete_all
    @account.cart.update_columns(offer_code: nil, updated_at: Time.current)
  end

  def valid_campaign_id
    return nil if marketing_campaign_id.blank?

    MarketingCampaign.currently_active.where(id: marketing_campaign_id).pick(:id)
  end

  def estimated_delivery
    return nil unless @shipping_address

    date = serviceability[:estimated_delivery_to]
    date.present? ? Time.zone.parse(date.to_s) : nil
  rescue ArgumentError
    nil
  end

  def serviceability
    return {} unless @shipping_address

    @serviceability ||= PincodeServiceabilityService.check(pincode: @shipping_address.pincode, cod: cash_on_delivery?) || {}
  rescue StandardError => e
    Rails.logger.warn("[Checkout] serviceability lookup failed: #{e.message}")
    @serviceability = {}
  end

  def cod_available?
    pin = @shipping_address && ServiceablePincode.find_by(pincode: @shipping_address.pincode)
    pin.nil? ? true : pin.cod_available?
  end

  def notify_order_placed
    return unless @order

    NotificationMailer.order_created(@account, @order).deliver_later if @account.email.present?
    if @order.respond_to?(:cash_on_delivery?) ? @order.cash_on_delivery? : @order.payment_method.to_s.in?(%w[cod cash_on_delivery])
      AlertService.notify(
        title: "New COD order ##{@order.order_number}",
        message: "#{@account.full_name.presence || 'A customer'} placed a cash-on-delivery order of ₹#{@order.total_amount}. It is ready to pack.",
        severity: "info", context: { order_number: @order.order_number }
      )
    end
    NotificationService.notify(
      account: @account,
      event_type: "order_placed",
      title: "Order ##{@order.order_number} Placed",
      message: "Thank you for your order of ₹#{@order.total_amount}.",
      notifiable: @order,
      action_url: "/orders/#{@order.order_number}",
      idempotency_key: "order_placed_#{@order.id}",
      send_email: false
    )
    AlertService.notify(
      title: "New Order Placed: ##{@order.order_number}",
      message: "Customer #{@account.full_name.presence || @account.email} placed a #{@order.payment_method.to_s.upcase} order of ₹#{@order.total_amount}.",
      severity: "info",
      context: { order_number: @order.order_number, total_amount: @order.total_amount.to_f, payment_method: @order.payment_method }
    )
  end

  def validate_entities_and_stock
    errors.add(:account_id, "is invalid") unless @account&.active_session_allowed?
    return unless @account

    unless @account.email_verified?
      errors.add(:base, "Please verify your email address before placing an order.")
      @error_code = "email_not_verified"
    end
    errors.add(:shipping_address_id, "does not belong to your account") unless @shipping_address
    errors.add(:billing_address_id, "does not belong to your account") unless @billing_address

    items = cart_items
    if items.empty?
      errors.add(:base, "Cart is empty")
      return
    end

    if @shipping_address && ServiceablePincode.exists?
      pin_rec = ServiceablePincode.find_by(pincode: @shipping_address.pincode)
      if pin_rec.nil? || !pin_rec.serviceable?
        errors.add(:shipping_address_id, "pincode #{@shipping_address.pincode} is not currently serviceable")
      elsif cash_on_delivery? && !pin_rec.cod_available?
        errors.add(:payment_method, "Cash on Delivery is not available for pincode #{@shipping_address.pincode}")
      end
    end

    items.each do |item|
      if item.product.nil? || item.product.deleted? || !item.product.active? || item.variant.nil? || item.variant.deleted?
        errors.add(:base, "#{item.product&.name || 'Product'} is no longer available")
      elsif item.variant.available_quantity < item.qty
        errors.add(:base, "Only #{item.variant.available_quantity} unit(s) available for #{item.product.name}")
      end
    end

    requested_code = offer_code.presence || @account.cart&.offer_code
    if requested_code.present?
      if @offer.nil?
        errors.add(:offer_code, "is invalid")
      elsif (reason = @offer.rejection_reason(@account, items.sum { |i| (i.variant&.price || 0).to_d * i.qty }, cart_items: items))
        errors.add(:base, reason)
      end
    end
  end

  def cart_items
    return [] unless @account&.cart

    @cart_items ||= @account.cart.cart_items.includes(
      :variant,
      product: [ { subcategory: :category }, { variants: { product_images_attachments: :blob } } ]
    ).to_a
  end
end
