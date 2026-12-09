module Api
  class CategoriesController < ApplicationController
    skip_before_action :authenticate_request

    def index
      data = Rails.cache.fetch("catalog/categories", expires_in: 10.minutes) do
        categories = Category.includes(:subcategories, cat_icon_attachment: :blob).order(:name)
        ActiveModelSerializers::SerializableResource.new(categories, each_serializer: CategorySerializer).as_json
      end

      render json: {
        success: true,
        data: data,
        message: "Categories fetched successfully"
      }, status: :ok
    end

    def show
      category = Category.includes(:subcategories, cat_icon_attachment: :blob).find_by(slug: params[:slug] || params[:id])
      if category
        render json: {
          success: true,
          data: CategorySerializer.new(category),
          message: "Category details fetched successfully"
        }, status: :ok
      else
        render json: { success: false, errors: ["Category not found"] }, status: :not_found
      end
    end
  end
end
