module Api
  class SubcategoriesController < ApplicationController
    skip_before_action :authenticate_request
    before_action :set_category, except: [ :all_subcategory ]

    def index
      render_success(serialize(@category.subcategories.includes(:category, img_icon_attachment: :blob).order(:name)))
    end

    def all_subcategory
      data = Rails.cache.fetch("catalog/all_subcategories", expires_in: 10.minutes) do
        serialize(Subcategory.includes(:category, img_icon_attachment: :blob).order(:name))
      end
      render_success(data)
    end

    def show
      render_success(serialize([ @category.subcategories.includes(:category, img_icon_attachment: :blob).find_by!(slug: params[:slug]) ]).first)
    end

    private

    def set_category
      @category = Category.find_by!(slug: params[:category_slug])
    end

    def serialize(subcategories)
      list = subcategories.to_a
      counts = Product.active.where(subcategory_id: list.map(&:id)).group(:subcategory_id).count
      ActiveModelSerializers::SerializableResource.new(list, each_serializer: SubcategorySerializer, product_counts: counts).as_json
    end
  end
end
