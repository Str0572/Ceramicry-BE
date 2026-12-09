module Api
  class CartsController < ApplicationController
    before_action :set_cart
    before_action :set_cart_item, only: [:update_item, :remove_item]

    def current_cart
      cart = load_cart_with_relations(@cart.id)
      render json: {
        success: true,
        data: CartSerializer.new(cart),
        message: cart.cart_items.any? ? "Cart fetched successfully" : "Cart is empty"
      }, status: :ok
    end

    def add_item
      product = find_active_product
      variant = product&.variants&.active&.find_by(id: params[:variant_id])

      return render json: { success: false, errors: ["Product or variant not found"] }, status: :not_found unless product && variant
      return render json: { success: false, errors: ["This product variant is currently out of stock"] }, status: :unprocessable_entity unless product.sellable? && variant.sellable?

      quantity_to_add = params[:qty].to_i.positive? ? params[:qty].to_i : 1
      item = @cart.cart_items.find_by(product: product, variant: variant)
      new_qty = item ? item.qty + quantity_to_add : quantity_to_add

      if new_qty > variant.available_quantity
        return render json: {
          success: false,
          errors: ["Only #{variant.available_quantity} unit(s) available in stock"]
        }, status: :unprocessable_entity
      end

      if item
        item.update!(qty: new_qty, total_price: new_qty * variant.price)
      else
        @cart.cart_items.create!(
          product: product,
          variant: variant,
          qty: new_qty,
          total_price: new_qty * variant.price
        )
      end

      cart = load_cart_with_relations(@cart.id)
      render json: {
        success: true,
        data: CartSerializer.new(cart),
        message: "Added to cart"
      }, status: :created
    end

    def update_item
      qty = params[:qty].to_i
      return render json: { success: false, errors: ["Quantity must be greater than 0"] }, status: :unprocessable_entity if qty <= 0

      variant = @item.variant
      if variant.nil? || variant.deleted?
        return render json: { success: false, errors: ["Variant is no longer available"] }, status: :unprocessable_entity
      end

      if qty > variant.available_quantity
        return render json: {
          success: false,
          errors: ["Only #{variant.available_quantity} unit(s) available in stock"]
        }, status: :unprocessable_entity
      end

      if @item.update(qty: qty, total_price: qty * variant.price)
        cart = load_cart_with_relations(@cart.id)
        render json: {
          success: true,
          data: CartSerializer.new(cart),
          message: "Cart updated"
        }, status: :ok
      else
        render json: { success: false, errors: @item.errors.full_messages }, status: :unprocessable_entity
      end
    end

    def remove_item
      @item.destroy!
      cart = load_cart_with_relations(@cart.id)
      render json: {
        success: true,
        data: CartSerializer.new(cart),
        message: cart.cart_items.any? ? "Item removed from cart" : "Cart is empty"
      }, status: :ok
    end

    private

    def find_active_product
      if params[:product_slug].present?
        Product.active.find_by(slug: params[:product_slug])
      elsif params[:product_id].present?
        Product.active.find_by(slug: params[:product_id]) || Product.active.find_by(id: params[:product_id])
      end
    end

    def load_cart_with_relations(cart_id)
      Cart.includes(
        :account,
        cart_items: [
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
        ]
      ).find(cart_id)
    end

    def set_cart
      @cart = current_user.cart || current_user.create_cart
    end

    def set_cart_item
      @item = @cart.cart_items.find_by(id: params[:cart_item_id])
      render json: { success: false, errors: ["Cart item not found"] }, status: :not_found unless @item
    end
  end
end
