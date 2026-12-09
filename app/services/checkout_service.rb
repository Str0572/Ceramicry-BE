class CheckoutService
  include ActiveModel::Model
  include ActiveModel::Attributes

  FREE_SHIPPING_THRESHOLD = 10_000.to_d
  FLAT_SHIPPING_FEE = 199.to_d

  attribute :account_id, :integer
  attribute :shipping_address_id, :integer
  attribute :billing_address_id, :integer
  attribute :payment_method, :string
  attribute :notes, :string
  attribute :offer_code, :string
  attribute :order_number, :string
  attribute :marketing_campaign_id, :integer

  validates :account_id, :shipping_address_id, :billing_address_id, presence: true
  validates :payment_method, inclusion: { in: Order.payment_methods.keys }, allow_blank: true
  validate :validate_entities_and_stock

  def initialize(attributes = {})
    super
    @account = Account.find_by(id: account_id) if account_id.present?
    @shipping_address = @account&.addresses&.find_by(id: shipping_address_id) if shipping_address_id.present?
    @billing_address = @account&.addresses&.find_by(id: billing_address_id) if billing_address_id.present?
    @offer = Offer.find_by(code: offer_code.to_s.strip.upcase) if offer_code.present?
    @order_number = attributes[:order_number]
  end

  def preview_summary
    return nil unless valid?

    items = cart_items
    sub = cart_subtotal(items)
    gst = GstCalculator.calculate_for_items(items: items, shipping_state: @shipping_address&.state)
    shipping = calculate_shipping(sub)
    discount = calculate_discount(sub, items)
    auto_discount = calculate_automatic_discount(items, discount)
    total = [gst[:taxable_subtotal] + gst[:tax_amount] + shipping - discount - auto_discount, 0.to_d].max.round(2)

    {
      items: items,
      subtotal: sub.to_f.round(2),
      tax_amount: gst[:tax_amount].to_f.round(2),
      cgst_amount: gst[:cgst_amount].to_f.round(2),
      sgst_amount: gst[:sgst_amount].to_f.round(2),
      igst_amount: gst[:igst_amount].to_f.round(2),
      gst_type: gst[:gst_type],
      place_of_supply: gst[:place_of_supply],
      shipping_amount: shipping.to_f.round(2),
      discount_amount: discount.to_f.round(2),
      automatic_discount_amount: auto_discount.to_f.round(2),
      total_amount: total.to_f.round(2)
    }
  end

  def call
    return false unless valid?

    method = payment_method.presence || "cash_on_delivery"

    ActiveRecord::Base.transaction do
      items = cart_items.to_a
      raise "Cart is empty" if items.empty?

      variant_ids = items.filter_map(&:variant_id).uniq.sort
      locked_variants = Variant.lock.where(id: variant_ids).index_by(&:id)

      items.each do |cart_item|
        variant = locked_variants[cart_item.variant_id]
        if variant.nil? || variant.deleted? || cart_item.product.nil? || cart_item.product.deleted? || !cart_item.product.active?
          raise "#{cart_item.product&.name || 'Item'} is no longer available"
        end
        if variant.available_quantity < cart_item.qty
          raise "Insufficient stock for #{cart_item.product.name} (#{variant.sku}). Available: #{variant.available_quantity}"
        end
      end

      sub = cart_subtotal(items)
      gst = GstCalculator.calculate_for_items(items: items, shipping_state: @shipping_address&.state)
      shipping = calculate_shipping(sub)
      discount = 0.to_d

      if @offer
        @offer.with_lock do
          unless @offer.valid_for?(@account, sub, cart_items: items)
            raise "Offer code #{@offer.code} is no longer valid"
          end
          discount = @offer.apply_discount(sub, cart_items: items)
        end
      end

      auto_discount = calculate_automatic_discount(items, discount)
      total = [gst[:taxable_subtotal] + gst[:tax_amount] + shipping - discount - auto_discount, 0.to_d].max.round(2)

      @order = Order.create!(
        account: @account,
        shipping_address: @shipping_address,
        billing_address: @billing_address,
        payment_method: method,
        notes: notes,
        subtotal: sub,
        tax_amount: gst[:tax_amount],
        cgst_amount: gst[:cgst_amount],
        sgst_amount: gst[:sgst_amount],
        igst_amount: gst[:igst_amount],
        gst_type: gst[:gst_type],
        place_of_supply: gst[:place_of_supply],
        seller_state: gst[:seller_state],
        shipping_amount: shipping,
        discount_amount: discount,
        automatic_discount_amount: auto_discount,
        offer: @offer,
        marketing_campaign_id: marketing_campaign_id,
        total_amount: total,
        order_number: @order_number
      )

      if @offer
        OfferUsage.create!(offer: @offer, account: @account, order: @order, used_at: Time.current)
      end

      items.each do |cart_item|
        variant = locked_variants[cart_item.variant_id]
        unit_price = variant.price.to_d
        line_total = (unit_price * cart_item.qty).round(2)
        bd = gst[:items][cart_item.id] || {}

        OrderItem.create!(
          order: @order,
          product: cart_item.product,
          variant: variant,
          quantity: cart_item.qty,
          unit_price: unit_price,
          total_price: line_total,
          tax_rate: cart_item.product.tax_rate.to_d,
          tax_amount: bd[:tax_amount] || 0.to_d,
          cgst_amount: bd[:cgst_amount] || 0.to_d,
          sgst_amount: bd[:sgst_amount] || 0.to_d,
          igst_amount: bd[:igst_amount] || 0.to_d,
          tax_inclusive: bd[:tax_inclusive] || false,
          hsn_code: bd[:hsn_code] || cart_item.product.hsn_code,
          unit_cost: variant.cost_price
        )
      end

      if method == "online_payment" && total > 0
        # Reserve stock atomically until Cashfree confirmation/webhook or 15-min expiry
        InventoryReservationService.reserve_for_order!(account: @account, order: @order, items: items)
        PaymentLedgerService.record_initiated!(order: @order, gateway: "cashfree", idempotency_key: "init_#{@order.order_number}")
      else
        InventoryService.deduct_for_order!(order: @order, items: items, actor: @account)
        if method == "cash_on_delivery"
          CodCollection.create!(
            order: @order,
            expected_amount: @order.total_amount,
            status: "pending"
          )
        end
        @order.assign_invoice_number!
      end

      @account.update_column(:last_order_at, Time.current)
      AbandonedCartEvent.where(cart_id: @account.cart.id, status: %w[detected reminded])
                        .update_all(status: "recovered", recovered_at: Time.current, recovered_order_id: @order.id)
      @account.cart.clear
    end

    if @order
      NotificationMailer.order_created(@account, @order).deliver_later if @account.email.present?
      NotificationService.notify(
        account: @account,
        event_type: "order_placed",
        title: "Order ##{@order.order_number} Placed",
        message: "Thank you for your order of ₹#{@order.total_amount}.",
        notifiable: @order,
        action_url: "/orders/#{@order.order_number}",
        idempotency_key: "order_placed_#{@order.id}"
      )
    end
    @order
  rescue => e
    errors.add(:base, e.message)
    false
  end

  def order
    @order
  end

  private

  def validate_entities_and_stock
    errors.add(:account_id, "is invalid") unless @account&.active_session_allowed?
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
      elsif (payment_method.presence || "cash_on_delivery") == "cash_on_delivery" && !pin_rec.cod_available?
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

    if offer_code.present? && (@offer.nil? || !@offer.valid_for?(@account, cart_subtotal(items), cart_items: items))
      errors.add(:offer_code, "is invalid or no longer applicable")
    end
  end

  def cart_items
    return [] unless @account&.cart

    @cart_items ||= @account.cart.cart_items.includes(
      :variant,
      {
        product: [
          :product_features,
          :product_specifications,
          :product_includes,
          { reviews: :account },
          { subcategory: :category },
          { variants: { product_images_attachments: :blob } }
        ]
      }
    ).to_a
  end

  def cart_subtotal(items = cart_items)
    items.sum { |item| (item.variant&.price || 0).to_d * item.qty }
  end

  def calculate_shipping(sub)
    settings = BusinessSetting.current
    threshold = settings.free_shipping_threshold.to_d
    return 0.to_d if sub > threshold

    if @shipping_address
      pin_rec = ServiceablePincode.find_by(pincode: @shipping_address.pincode)
      return pin_rec.shipping_charge_override.to_d if pin_rec&.shipping_charge_override.present?
    end

    settings.default_shipping_fee.to_d
  end

  def calculate_discount(sub, items = cart_items)
    return 0.to_d unless @offer && @offer.valid_for?(@account, sub, cart_items: items)

    @offer.apply_discount(sub, cart_items: items)
  end

  def calculate_automatic_discount(items, coupon_discount)
    return 0.to_d if coupon_discount > 0 && @offer && !@offer.stackable?

    sub = cart_subtotal(items)
    remaining = [sub - coupon_discount, 0.to_d].max
    best = AutomaticDiscount.currently_active.map { |ad| ad.compute_discount_for(items) }.max || 0.to_d
    [best, remaining].min.round(2)
  end
end
