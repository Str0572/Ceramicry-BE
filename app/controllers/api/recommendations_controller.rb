module Api
  class RecommendationsController < ApplicationController
    skip_before_action :authenticate_request

    def index
      account = optional_current_user
      guest_token = params[:guest_token].presence || request.headers["X-Guest-Token"].presence

      if ActiveModel::Type::Boolean.new.cast(params[:home])
        sections = RecommendationEngine.home_sections(account: account, guest_token: guest_token).map do |sec|
          {
            key: sec[:key],
            title: sec[:title],
            products: ActiveModelSerializers::SerializableResource.new(sec[:products], each_serializer: ProductSerializer)
          }
        end
        return render json: { success: true, data: sections }, status: :ok
      end

      product = if params[:product_slug].present?
                  Product.active.find_by(slug: params[:product_slug])
                elsif params[:product_id].present?
                  Product.active.find_by(id: params[:product_id])
                end

      type = params[:type].presence || "related"
      limit = [[params.fetch(:limit, 8).to_i, 1].max, 24].min
      products = RecommendationEngine.for_product(
        product: product,
        type: type,
        limit: limit,
        account: account,
        guest_token: guest_token
      )

      render json: {
        success: true,
        type: type,
        data: ActiveModelSerializers::SerializableResource.new(products, each_serializer: ProductSerializer)
      }, status: :ok
    end
  end
end
