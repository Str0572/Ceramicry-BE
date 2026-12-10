module Api
  class RecommendationsController < ApplicationController
    skip_before_action :authenticate_request

    def index
      account = optional_current_user
      guest_token = params[:guest_token].presence || request.headers["X-Guest-Token"].presence

      if ActiveModel::Type::Boolean.new.cast(params[:home])
        sections = RecommendationEngine.home_sections(account: account, guest_token: guest_token).map do |sec|
          { key: sec[:key], title: sec[:title], products: cards(sec[:products]) }
        end
        return render_success(sections)
      end

      product = if params[:product_slug].present?
                  Product.active.find_by(slug: params[:product_slug])
                elsif params[:product_id].present?
                  Product.active.find_by(id: params[:product_id])
                end
      type = params[:type].presence || "related"
      limit = [[params.fetch(:limit, 8).to_i, 1].max, 24].min
      products = RecommendationEngine.for_product(product: product, type: type, limit: limit, account: account, guest_token: guest_token)
      render_success(cards(products), meta: { type: type })
    end

    private

    def cards(products)
      ActiveModelSerializers::SerializableResource.new(products, each_serializer: ProductCardSerializer).as_json
    end
  end
end
