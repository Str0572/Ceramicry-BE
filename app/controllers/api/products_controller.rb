module Api
  class ProductsController < ApplicationController
    skip_before_action :authenticate_request

    def index
      base = Product.active.joins(:variants).where(variants: { deleted_at: nil })

      if params[:search].present?
        base = base.search_by_query(params[:search])
      end

      if params[:subcategory].present?
        slugs = params[:subcategory].to_s.split(",").map(&:strip).reject(&:empty?)
        sub_ids = Subcategory.where(slug: slugs).pluck(:id)
        if sub_ids.empty?
          return render json: { success: true, data: [], pagination: empty_pagination, products_count: 0, message: "No products found" }, status: :ok
        end
        base = base.where(subcategory_id: sub_ids)
      end

      if params[:category].present?
        slugs = params[:category].to_s.split(",").map(&:strip).reject(&:empty?)
        cat_ids = Category.where(slug: slugs).pluck(:id)
        if cat_ids.empty?
          return render json: { success: true, data: [], pagination: empty_pagination, products_count: 0, message: "No products found" }, status: :ok
        end
        base = base.joins(:subcategory).where(subcategories: { category_id: cat_ids })
      end

      if params[:material].present?
        materials = params[:material].to_s.split(",").map { |m| m.strip.downcase }.reject(&:empty?)
        base = base.where("LOWER(products.material) IN (?)", materials)
      end

      if params[:brand].present?
        brands = params[:brand].to_s.split(",").map { |b| b.strip.downcase }.reject(&:empty?)
        base = base.where("LOWER(products.brand) IN (?)", brands)
      end

      if params[:min_price].present?
        base = base.where("variants.price >= ?", params[:min_price].to_d)
      end

      if params[:max_price].present?
        base = base.where("variants.price <= ?", params[:max_price].to_d)
      end

      if ActiveModel::Type::Boolean.new.cast(params[:in_stock])
        base = base.where("variants.stock_quantity > 0")
      end

      if params[:min_rating].present?
        min_r = params[:min_rating].to_f
        rated_ids = Review.where(hidden: false).group(:product_id).having("AVG(rating) >= ?", min_r).pluck(:product_id)
        base = base.where(id: rated_ids)
      end

      grouped = base.group("products.id")

      ordered = case params[:sort_by]
                when "low_to_high"
                  grouped.order(Arel.sql("MIN(variants.price) ASC, products.id DESC"))
                when "high_to_low"
                  grouped.order(Arel.sql("MIN(variants.price) DESC, products.id DESC"))
                when "newest"
                  grouped.order(created_at: :desc)
                when "popular"
                  grouped.order(views_count: :desc, created_at: :desc)
                when "featured"
                  grouped.order(is_featured: :desc, created_at: :desc)
                when "top_rated"
                  grouped.left_joins(:reviews).order(Arel.sql("COALESCE(AVG(reviews.rating), 0) DESC, products.views_count DESC"))
                else
                  if params[:search].present?
                    q = params[:search].to_s.strip
                    sanitized_q = ActiveRecord::Base.connection.quote(q)
                    grouped.order(
                      Arel.sql(
                        "GREATEST(word_similarity(LOWER(#{sanitized_q}), LOWER(products.name)), word_similarity(LOWER(#{sanitized_q}), LOWER(products.material))) DESC, products.is_featured DESC, products.views_count DESC"
                      )
                    )
                  else
                    grouped.order(is_featured: :desc, created_at: :desc)
                  end
                end

      per_page = [[params.fetch(:per_page, 12).to_i, 1].max, 48].min
      page_num = [params.fetch(:page, 1).to_i, 1].max

      paginated_ids = ordered.page(page_num).per(per_page)
      ordered_ids = paginated_ids.map(&:id)

      products_by_id = Product.active
                              .includes(product_relations)
                              .where(id: ordered_ids)
                              .index_by(&:id)
      products = ordered_ids.filter_map { |pid| products_by_id[pid] }

      render json: {
        success: true,
        data: ActiveModelSerializers::SerializableResource.new(products, each_serializer: ProductSerializer),
        pagination: {
          current_page: paginated_ids.current_page,
          total_pages: paginated_ids.total_pages,
          total_count: paginated_ids.total_count,
          per_page: paginated_ids.limit_value
        },
        products_count: products.size,
        message: products.any? ? "Product list fetched successfully" : "No products found"
      }, status: :ok
    end

    def suggestions
      q = params[:q].to_s.strip
      if q.length < 1
        return render json: { success: true, data: { products: [], categories: [], subcategories: [] } }, status: :ok
      end

      cache_key = "search/suggestions/#{Digest::SHA256.hexdigest(q.downcase)}"
      payload = Rails.cache.fetch(cache_key, expires_in: 3.minutes) do
        matched_products = Product.active
                                  .joins(:variants)
                                  .where(variants: { deleted_at: nil })
                                  .search_by_query(q)
                                  .includes(variants: { product_images_attachments: :blob }, subcategory: :category)
                                  .distinct
                                  .limit(6)

        sanitized = "%#{ActiveRecord::Base.sanitize_sql_like(q.downcase)}%"
        matched_categories = Category.where("LOWER(name) LIKE ?", sanitized).limit(3)
        matched_subcategories = Subcategory.includes(:category).where("LOWER(name) LIKE ?", sanitized).limit(4)

        {
          products: matched_products.map do |p|
            v = p.variants.reject(&:deleted?).first
            img = v&.product_images&.attached? ? Rails.application.routes.url_helpers.rails_blob_url(v.product_images.first, only_path: false) : nil
            {
              name: p.name,
              slug: p.slug,
              material: p.material,
              category: p.subcategory&.category&.name,
              price: v&.price,
              original_price: v&.original_price,
              image: img
            }
          end,
          categories: matched_categories.map { |c| { name: c.name, slug: c.slug } },
          subcategories: matched_subcategories.map { |s| { name: s.name, slug: s.slug, category_slug: s.category&.slug } }
        }
      end

      render json: { success: true, data: payload }, status: :ok
    end

    def facets
      data = Rails.cache.fetch("catalog/facets", expires_in: 10.minutes) do
        active_products = Product.active.joins(:variants).where(variants: { deleted_at: nil })
        materials = active_products.where.not(material: [nil, ""]).distinct.pluck(:material).sort
        brands = active_products.where.not(brand: [nil, ""]).distinct.pluck(:brand).sort
        min_price = Variant.active.joins(:product).where(products: { deleted_at: nil }).minimum(:price)&.to_f || 0
        max_price = Variant.active.joins(:product).where(products: { deleted_at: nil }).maximum(:price)&.to_f || 0

        {
          materials: materials,
          brands: brands,
          price_range: { min: min_price, max: max_price }
        }
      end

      render json: { success: true, data: data }, status: :ok
    end

    def show
      product = Product.active.includes(product_relations).find_by(slug: params[:id])
      unless product
        return render json: { success: false, errors: ["Product not found"] }, status: :not_found
      end

      Product.increment_counter(:views_count, product.id)

      render json: {
        success: true,
        data: ProductSerializer.new(product),
        message: "Product details fetched successfully"
      }, status: :ok
    end

    def similar_product
      products = Product.active
                        .includes(product_relations)
                        .where(subcategory_id: params[:subcategory_id])
                        .where.not(id: params[:product_id])
                        .limit(4)

      render json: {
        success: true,
        data: ActiveModelSerializers::SerializableResource.new(products, each_serializer: ProductSerializer),
        message: products.any? ? "Similar products fetched successfully" : "No similar products found"
      }, status: :ok
    end

    private

    def product_relations
      [
        :product_features,
        :product_specifications,
        :product_includes,
        { reviews: :account },
        { subcategory: :category },
        { variants: { product_images_attachments: :blob } }
      ]
    end

    def empty_pagination
      { current_page: 1, total_pages: 0, total_count: 0, per_page: 12 }
    end
  end
end
