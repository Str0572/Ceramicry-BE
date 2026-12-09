module Api
  class RecentlyViewedController < ApplicationController
    skip_before_action :authenticate_request
    before_action :resolve_actor

    def index
      limit = [[params.fetch(:limit, 12).to_i, 1].max, 30].min
      scope = owner_scope
              .available_products
              .recent_first
              .limit(limit)

      product_ids = scope.pluck(:product_id).uniq
      products_by_id = Product.active
                              .includes(:product_features, :product_specifications, :product_includes, { reviews: :account }, { subcategory: :category }, { variants: { product_images_attachments: :blob } })
                              .where(id: product_ids)
                              .index_by(&:id)
      products = product_ids.filter_map { |pid| products_by_id[pid] }.select(&:sellable?)

      render json: {
        success: true,
        guest_token: @guest_token,
        data: ActiveModelSerializers::SerializableResource.new(products, each_serializer: ProductSerializer)
      }, status: :ok
    end

    def create
      product = find_product
      unless product&.active? && !product.deleted?
        return render json: { success: false, errors: ["Product not found"] }, status: :not_found
      end

      @guest_token ||= SecureRandom.urlsafe_base64(24) unless @account
      record = RecentlyViewedProduct.record_view!(
        product: product,
        account: @account,
        guest_token: @guest_token
      )

      render json: {
        success: true,
        guest_token: @guest_token,
        viewed_at: record&.viewed_at
      }, status: :created
    end

    def clear
      owner_scope.delete_all
      render json: {
        success: true,
        message: "Recently viewed history cleared"
      }, status: :ok
    end

    private

    def resolve_actor
      @account = optional_current_user
      @guest_token = params[:guest_token].presence || request.headers["X-Guest-Token"].presence
    end

    def owner_scope
      if @account
        RecentlyViewedProduct.where(account_id: @account.id)
      elsif @guest_token.present?
        RecentlyViewedProduct.where(guest_token: @guest_token.to_s)
      else
        RecentlyViewedProduct.none
      end
    end

    def find_product
      slug = params[:product_slug].presence || params[:id].presence
      return Product.find_by(slug: slug) if slug.present?
      return Product.find_by(id: params[:product_id]) if params[:product_id].present?

      nil
    end
  end
end
