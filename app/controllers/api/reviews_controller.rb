module Api
  class ReviewsController < ApplicationController
    skip_before_action :authenticate_request, only: [:index]
    before_action :set_product

    def index
      reviews = @product.reviews.where(hidden: false).includes(:account).order(created_at: :desc)
      render json: {
        success: true,
        data: ActiveModelSerializers::SerializableResource.new(reviews, each_serializer: ReviewSerializer),
        message: reviews.any? ? "Reviews fetched successfully" : "No reviews yet"
      }, status: :ok
    end

    def create
      review = @product.reviews.new(review_params)
      review.account = current_user
      review.verified = user_verified?

      if review.save
        Rails.cache.delete("catalog/featured_products")
        render json: {
          success: true,
          data: ReviewSerializer.new(review),
          message: "Review submitted successfully"
        }, status: :created
      else
        render json: { success: false, errors: review.errors.full_messages }, status: :unprocessable_entity
      end
    end

    private

    def set_product
      @product = Product.active.find_by(slug: params[:product_id]) || Product.active.find(params[:product_id])
    end

    def review_params
      params.require(:review).permit(:title, :comment, :rating)
    end

    def user_verified?
      current_user.orders
                  .joins(:order_items)
                  .where(order_items: { product_id: @product.id })
                  .where.not(status: "cancelled")
                  .exists?
    end
  end
end
