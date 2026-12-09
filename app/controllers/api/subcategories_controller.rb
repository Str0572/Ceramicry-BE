module Api
  class SubcategoriesController < ApplicationController
    skip_before_action :authenticate_request
    before_action :set_category, except: [:all_subcategory]

    def index
      subcategories = @category.subcategories.includes(:category, :products, img_icon_attachment: :blob).order(:name)
      render json: {
        success: true,
        data: ActiveModelSerializers::SerializableResource.new(subcategories, each_serializer: SubcategorySerializer),
        message: "Subcategories fetched successfully"
      }, status: :ok
    end

    def all_subcategory
      data = Rails.cache.fetch("catalog/all_subcategories", expires_in: 10.minutes) do
        subcategories = Subcategory.includes(:category, :products, img_icon_attachment: :blob).order(:name)
        ActiveModelSerializers::SerializableResource.new(subcategories, each_serializer: SubcategorySerializer).as_json
      end

      render json: {
        success: true,
        data: data,
        message: "Subcategories fetched successfully"
      }, status: :ok
    end

    def show
      subcategory = @category.subcategories.includes(:category, :products, img_icon_attachment: :blob).find_by(slug: params[:slug] || params[:id])
      if subcategory
        render json: {
          success: true,
          data: SubcategorySerializer.new(subcategory),
          message: "Subcategory details fetched successfully"
        }, status: :ok
      else
        render json: { success: false, errors: ["Subcategory not found"] }, status: :not_found
      end
    end

    private

    def set_category
      @category = Category.find_by!(slug: params[:category_slug])
    end
  end
end
