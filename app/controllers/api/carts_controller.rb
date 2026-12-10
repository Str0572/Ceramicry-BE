module Api
  class CartsController < ApplicationController
    before_action :set_cart
    before_action :set_cart_item, only: [ :update_item, :destroy_item ]

    def show
      render_cart
    end

    def create_item
      product = find_active_product
      variant = product&.variants&.active&.find_by(id: params[:variant_id])
      return render_error("Product or variant not found", status: :not_found, code: "not_found") unless product && variant
      return render_error("This product variant is currently out of stock", code: "out_of_stock") unless product.sellable? && variant.sellable?

      quantity_to_add = params[:qty].to_i.positive? ? params[:qty].to_i : 1
      @cart.with_lock do
        item = @cart.cart_items.find_by(product: product, variant: variant)
        new_qty = (item&.qty || 0) + quantity_to_add
        if new_qty > variant.reload.available_quantity
          raise ApiResponse::ApiError.new("Only #{variant.available_quantity} unit(s) available in stock", code: "insufficient_stock")
        end

        item ? item.update!(qty: new_qty) : @cart.cart_items.create!(product: product, variant: variant, qty: new_qty)
        @cart.touch
      end

      render_cart(message: "Added to cart", status: :created)
    end

    def update_item
      qty = params[:qty].to_i
      return render_error("Quantity must be greater than 0", code: "invalid_quantity", field: "qty") if qty <= 0

      variant = @item.variant
      return render_error("Variant is no longer available", code: "item_unavailable") if variant.nil? || variant.deleted?
      if qty > variant.available_quantity
        return render_error("Only #{variant.available_quantity} unit(s) available in stock", code: "insufficient_stock")
      end

      @item.update!(qty: qty)
      @cart.touch
      render_cart(message: "Cart updated")
    end

    def destroy_item
      @item.destroy!
      @cart.touch
      render_cart(message: "Item removed from cart")
    end

    def apply_coupon
      code = params[:code].to_s.strip.upcase
      offer = Offer.find_by(code: code)
      # Private codes can still be typed in; targeting rules are enforced by rejection_reason.
      return render_error("Invalid coupon code", status: :not_found, code: "invalid_coupon", field: "code") unless offer

      items = cart_items
      subtotal = items.sum { |i| i.variant&.price.to_d * i.qty }
      if (reason = offer.rejection_reason(current_user, subtotal, cart_items: items.presence))
        return render_error(reason, code: "coupon_not_applicable", field: "code")
      end

      @cart.update!(offer_code: offer.code)
      render_cart(message: "Coupon #{offer.code} applied")
    end

    def remove_coupon
      @cart.update!(offer_code: nil)
      render_cart(message: "Coupon removed")
    end

    private

    def render_cart(message: nil, status: :ok)
      cart = Cart.includes(cart_items: [ { variant: { product_images_attachments: :blob } },
                                        { product: [ { subcategory: :category }, { variants: { product_images_attachments: :blob } } ] } ])
                 .find(@cart.id)
      items = cart.cart_items.to_a
      offer = cart.offer_code.present? ? Offer.find_by(code: cart.offer_code) : nil
      coupon = coupon_state(offer, items)
      pricing = OrderPricing.new(items: items, shipping_address: current_user.addresses.default.first,
                                 offer: coupon&.dig(:valid) ? offer : nil, account: current_user)

      render_success(
        CartSerializer.new(cart, coupon: coupon, pricing: pricing.summary.except(:offer_code)).as_json,
        message: message,
        status: status
      )
    end

    # A saved coupon can stop applying (cart changed, coupon expired): report it instead of silently dropping it.
    def coupon_state(offer, items)
      return nil if @cart.offer_code.blank?
      return { code: @cart.offer_code, valid: false, message: "This coupon no longer exists" } unless offer

      subtotal = items.sum { |i| i.variant&.price.to_d * i.qty }
      reason = items.empty? ? "Add items to use this coupon" : offer.rejection_reason(current_user, subtotal, cart_items: items)
      discount = reason ? 0 : offer.apply_discount(subtotal, cart_items: items).to_f
      { code: offer.code, valid: reason.nil?, message: reason, discount: discount, description: offer.description }
    end

    def cart_items
      @cart.cart_items.includes(:variant, product: :subcategory).to_a
    end

    def find_active_product
      if params[:product_slug].present?
        Product.active.find_by(slug: params[:product_slug])
      elsif params[:product_id].present?
        Product.active.find_by(id: params[:product_id])
      end
    end

    def set_cart
      @cart = current_user.cart || current_user.create_cart!
    end

    def set_cart_item
      @item = @cart.cart_items.find_by(id: params[:id])
      render_error("Cart item not found", status: :not_found, code: "not_found") unless @item
    end
  end
end
