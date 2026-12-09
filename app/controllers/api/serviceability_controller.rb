module Api
  class ServiceabilityController < ApplicationController
    skip_before_action :authenticate_request

    def check
      product = Product.active.find_by(slug: params[:product_slug]) if params[:product_slug].present?
      cod = ActiveModel::Type::Boolean.new.cast(params.fetch(:cod, true))
      weight = params[:weight].present? ? params[:weight].to_f : 0.5

      result = PincodeServiceabilityService.check(
        pincode: params[:pincode],
        product: product,
        cod: cod,
        weight: weight
      )

      status_code = result[:valid] ? :ok : :unprocessable_entity
      render json: {
        success: result[:valid],
        data: result,
        errors: result[:error] ? [result[:error]] : []
      }, status: status_code
    end
  end
end
