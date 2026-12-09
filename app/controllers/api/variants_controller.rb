module Api
  class VariantsController < ApplicationController
    skip_before_action :authenticate_request
    before_action :set_product

    def index
      variants = @product.variants.active.includes(product_images_attachments: :blob)
      render json: {
        success: true,
        data: ActiveModelSerializers::SerializableResource.new(variants, each_serializer: VariantSerializer),
        message: "Variant list fetched successfully"
      }, status: :ok
    end

    def show
      variant = @product.variants.active.includes(product_images_attachments: :blob).find_by(id: params[:id])
      if variant
        render json: {
          success: true,
          data: VariantSerializer.new(variant),
          message: "Variant details fetched successfully"
        }, status: :ok
      else
        render json: { success: false, errors: ["Variant not found"] }, status: :not_found
      end
    end

    private

    def set_product
      @product = Product.active.find_by(slug: params[:product_id]) || Product.active.find(params[:product_id])
    end
  end
end
