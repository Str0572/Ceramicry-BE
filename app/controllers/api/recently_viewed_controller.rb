module Api
  class RecentlyViewedController < ApplicationController
    skip_before_action :authenticate_request
    before_action :resolve_actor

    def index
      limit = [ [ params.fetch(:limit, 12).to_i, 1 ].max, 30 ].min
      scope = owner_scope
              .available_products
              .recent_first
              .limit(limit)

      product_ids = scope.pluck(:product_id).uniq
      products_by_id = Product.active.includes(Product::CARD_RELATIONS).where(id: product_ids).index_by(&:id)
      products = product_ids.filter_map { |pid| products_by_id[pid] }.select(&:sellable?)

      render_success(
        ActiveModelSerializers::SerializableResource.new(products, each_serializer: ProductCardSerializer).as_json,
        meta: { guest_token: @guest_token }
      )
    end

    def create
      product = find_product
      return render_error("Product not found", status: :not_found, code: "not_found") unless product&.active? && !product.deleted?

      @guest_token ||= SecureRandom.urlsafe_base64(24) unless @account
      record = RecentlyViewedProduct.record_view!(
        product: product,
        account: @account,
        guest_token: @guest_token
      )

      render_success({ viewed_at: record&.viewed_at }, meta: { guest_token: @guest_token }, status: :created)
    end

    def clear
      owner_scope.delete_all
      render_success(nil, message: "Recently viewed history cleared")
    end

    private

    def resolve_actor
      @account = optional_current_user
      token = params[:guest_token].presence || request.headers["X-Guest-Token"].presence
      @guest_token = token.to_s.match?(/\A[A-Za-z0-9_\-]{16,64}\z/) ? token.to_s : nil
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
      return Product.active.find_by(slug: slug) if slug.present?
      return Product.active.find_by(id: params[:product_id]) if params[:product_id].present?

      nil
    end
  end
end
