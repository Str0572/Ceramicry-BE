module Api
  class ServiceabilityController < ApplicationController
    skip_before_action :authenticate_request

    def check
      unless params[:pincode].to_s.match?(/\A\d{6}\z/)
        return render_error("Please enter a valid 6-digit pincode", code: "invalid_pincode", field: "pincode")
      end

      product = Product.active.find_by(slug: params[:product_slug]) if params[:product_slug].present?
      result = PincodeServiceabilityService.check(
        pincode: params[:pincode],
        product: product,
        cod: ActiveModel::Type::Boolean.new.cast(params.fetch(:cod, true)),
        weight: params[:weight].present? ? params[:weight].to_f.clamp(0.1, 50) : 0.5
      )
      return render_error(result[:error] || "This pincode is not serviceable", code: "not_serviceable", field: "pincode") unless result[:valid]

      render_success(result)
    end
  end
end
