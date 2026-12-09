module Api
  class OffersController < ApplicationController
    before_action :authenticate_request
    before_action :set_offer, only: [:apply]

    def index
      offers = Offer.active.includes(:offer_usages).order(created_at: :desc)
      render json: {
        success: true,
        data: ActiveModelSerializers::SerializableResource.new(offers, each_serializer: OfferSerializer)
      }, status: :ok
    end

    def apply
      items = current_user.cart&.cart_items&.includes(:variant, product: :subcategory)&.to_a || []
      total_amount = items.any? ? items.sum { |i| (i.variant&.price || 0).to_d * i.qty } : params[:total_amount].to_d
      offer = @offer
      account = current_user

      return render json: { success: false, errors: ["Invalid coupon code"] }, status: :not_found unless offer
      return render json: { success: false, errors: ["Coupon has not started yet"] }, status: :unprocessable_entity if offer.not_started?
      return render json: { success: false, errors: ["Coupon expired"] }, status: :unprocessable_entity if offer.expired?
      return render json: { success: false, errors: ["Coupon is not active"] }, status: :unprocessable_entity unless offer.active?
      return render json: { success: false, errors: ["Minimum order of ₹#{offer.min_order} required"] }, status: :unprocessable_entity if total_amount < offer.min_order.to_d
      return render json: { success: false, errors: ["Offer usage limit reached"] }, status: :unprocessable_entity if offer.usage_exceeded?
      return render json: { success: false, errors: ["You have reached the usage limit for this coupon"] }, status: :unprocessable_entity if offer.customer_limit_exceeded?(account)
      return render json: { success: false, errors: ["This coupon is valid for first orders only"] }, status: :unprocessable_entity if offer.first_order_only? && account.orders.where.not(status: "cancelled").exists?
      unless offer.valid_for?(account, total_amount, cart_items: items.presence)
        return render json: { success: false, errors: ["This coupon is not applicable to items in your cart"] }, status: :unprocessable_entity
      end

      discount = offer.apply_discount(total_amount, cart_items: items.presence)

      render json: {
        success: true,
        message: "Offer applied successfully",
        discount: discount.to_f.round(2),
        final_amount: [(total_amount - discount).to_f.round(2), 0.0].max
      }, status: :ok
    end

    def available
      items = current_user.cart&.cart_items&.includes(:variant, product: :subcategory)&.to_a || []
      subtotal = items.sum { |i| (i.variant&.price || 0).to_d * i.qty }
      offers = Offer.available_for_account(current_user, subtotal, cart_items: items.presence)
      render json: {
        success: true,
        data: ActiveModelSerializers::SerializableResource.new(offers, each_serializer: OfferSerializer)
      }, status: :ok
    end

    private

    def set_offer
      @offer = Offer.find_by(code: params[:code].to_s.strip.upcase)
    end
  end
end
