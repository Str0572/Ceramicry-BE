module Api
  class OffersController < ApplicationController
    # Only offers this customer can actually use are listed; private/targeted codes stay hidden.
    def index
      render_success(serialize(available_offers))
    end

    def available
      render_success(serialize(available_offers))
    end

    # Preview a code against the current cart without applying it.
    def apply
      offer = Offer.find_by(code: params[:code].to_s.strip.upcase)
      return render_error("Invalid coupon code", status: :not_found, code: "invalid_coupon") unless offer

      items = cart_items
      subtotal = items.sum { |i| (i.variant&.price || 0).to_d * i.qty }
      if (reason = offer.rejection_reason(current_user, subtotal, cart_items: items.presence))
        return render_error(reason, code: "coupon_not_applicable")
      end

      discount = offer.apply_discount(subtotal, cart_items: items.presence)
      render_success(
        { code: offer.code, discount: discount.to_f.round(2), final_amount: [ (subtotal - discount).to_f.round(2), 0.0 ].max },
        message: "Offer applied successfully"
      )
    end

    private

    def cart_items
      current_user.cart&.cart_items&.includes(:variant, product: :subcategory)&.to_a || []
    end

    def available_offers
      items = cart_items
      subtotal = items.sum { |i| (i.variant&.price || 0).to_d * i.qty }
      Offer.available_for_account(current_user, subtotal, cart_items: items.presence)
    end

    def serialize(offers)
      ActiveModelSerializers::SerializableResource.new(offers, each_serializer: OfferSerializer).as_json
    end
  end
end
