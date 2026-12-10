module Api
  class ReviewsController < ApplicationController
    skip_before_action :authenticate_request, only: [ :index ]
    before_action :set_product

    DELIVERED_STATUSES = %w[delivered return_requested return_rejected].freeze

    def index
      reviews = @product.reviews.where(hidden: false).includes(:account, images_attachments: :blob)
                        .order(created_at: :desc).page(params[:page]).per(per_page_param(10, 50))
      distribution = @product.reviews.where(hidden: false).group(:rating).count
      render_success(
        ActiveModelSerializers::SerializableResource.new(reviews, each_serializer: ReviewSerializer).as_json,
        meta: pagination_meta(reviews).merge(
          summary: {
            average_rating: @product.rating_average.to_f,
            review_count: @product.reviews_count.to_i,
            distribution: (1..5).to_h { |star| [ star, distribution[star].to_i ] }
          }
        )
      )
    end

    # Accepts JSON or multipart/form-data (review[title], review[comment], review[rating], review[images][]).
    def create
      review = @product.reviews.new(review_params.except(:images))
      review.account = current_user
      review.verified = verified_buyer?
      images = Array(review_params[:images]).compact_blank
      return render_error("You can upload at most #{Review::MAX_IMAGES} photos", code: "too_many_images", field: "images") if images.size > Review::MAX_IMAGES

      review.images.attach(images) if images.any?
      return render_record_errors(review) unless review.save

      render_success(ReviewSerializer.new(review), message: "Review submitted successfully", status: :created)
    end

    private

    def set_product
      @product = Product.active.find_by(slug: params[:product_id]) || Product.active.find_by!(id: params[:product_id])
    end

    def review_params
      params.require(:review).permit(:title, :comment, :rating, images: [])
    end

    # "Verified buyer" only when the customer actually received this product.
    def verified_buyer?
      current_user.orders.where(status: DELIVERED_STATUSES)
                  .joins(:order_items).where(order_items: { product_id: @product.id }).exists?
    end
  end
end
