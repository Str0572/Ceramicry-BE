module Api
  class VariantsController < ApplicationController
    skip_before_action :authenticate_request
    before_action :set_product

    def index
      variants = @product.variants.active.includes(product_images_attachments: :blob)
      render_success(ActiveModelSerializers::SerializableResource.new(variants, each_serializer: VariantSerializer).as_json)
    end

    def show
      render_success(VariantSerializer.new(@product.variants.active.includes(product_images_attachments: :blob).find(params[:id])))
    end

    private

    def set_product
      @product = Product.active.find_by!(slug: params[:product_id])
    end
  end
end
