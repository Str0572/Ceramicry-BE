module Api
  class CategoriesController < ApplicationController
    skip_before_action :authenticate_request

    def index
      data = Rails.cache.fetch("catalog/categories", expires_in: 10.minutes) do
        categories = Category.includes(cat_icon_attachment: :blob, subcategories: { img_icon_attachment: :blob }).order(:name)
        ActiveModelSerializers::SerializableResource.new(categories, each_serializer: CategorySerializer).as_json
      end
      render_success(data)
    end

    def show
      category = Category.includes(cat_icon_attachment: :blob, subcategories: { img_icon_attachment: :blob }).find_by!(slug: params[:slug])
      render_success(CategorySerializer.new(category))
    end
  end
end
