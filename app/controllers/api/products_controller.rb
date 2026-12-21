module Api
  class ProductsController < ApplicationController
    skip_before_action :authenticate_request

    LIST_CACHE_TTL = 5.minutes

    def index
      per_page = per_page_param(12, 48)
      page_num = [ params.fetch(:page, 1).to_i, 1 ].max
      cache_key = [ "catalog/list", catalog_version, request.query_parameters.except("_").sort.to_h.to_query ].join("/")

      payload = Rails.cache.fetch(cache_key, expires_in: LIST_CACHE_TTL) do
        ordered = sorted_scope(filtered_scope)
        page = ordered.page(page_num).per(per_page)
        ids = page.map(&:id)
        by_id = Product.where(id: ids).includes(Product::CARD_RELATIONS).index_by(&:id)
        products = ids.filter_map { |pid| by_id[pid] }
        {
          data: ActiveModelSerializers::SerializableResource.new(products, each_serializer: ProductCardSerializer).as_json,
          meta: pagination_meta(page)
        }
      end

      render_success(payload[:data], meta: payload[:meta])
    end

    def suggestions
      q = params[:q].to_s.strip
      return render_success({ products: [], categories: [], subcategories: [], related: [], popular: [] }) if q.length < 2

      payload = Rails.cache.fetch("search/suggestions/v2/#{catalog_version}/#{Digest::SHA256.hexdigest(q.downcase)}", expires_in: 3.minutes) do
        live = Product.active.where(id: Variant.active.select(:product_id))
        products = live.search_by_query(q)
                       .order(Arel.sql(Product.search_rank_sql(q) + " DESC"))
                       .includes(Product::CARD_RELATIONS)
                       .limit(6).to_a

        # Every word the shopper might mean also finds its collections ("plate" shows Dinner Plates).
        words = [ q ] + SearchSynonyms.alternates(q)
        patterns = words.map { |w| "%#{ActiveRecord::Base.sanitize_sql_like(w.downcase)}%" }
        categories = Category.where(patterns.map { "name ILIKE ?" }.join(" OR "), *patterns).limit(3)
        subcategories = Subcategory.includes(:category).where(patterns.map { "subcategories.name ILIKE ?" }.join(" OR "), *patterns).limit(4)

        # "You may also like": same collections as the matches, minus what is already listed.
        related = []
        if products.any?
          related = live.where(subcategory_id: products.map(&:subcategory_id).compact.uniq)
                        .where.not(id: products.map(&:id))
                        .order(is_featured: :desc, reviews_count: :desc)
                        .includes(Product::CARD_RELATIONS).limit(4).to_a
        end

        # Nothing matched: offer popular products instead of a dead end.
        popular = products.empty? ? live.order(is_featured: :desc, reviews_count: :desc).includes(Product::CARD_RELATIONS).limit(4).to_a : []
        as_cards = ->(list) { ActiveModelSerializers::SerializableResource.new(list, each_serializer: ProductCardSerializer).as_json }

        {
          products: as_cards.call(products),
          categories: categories.map { |c| { name: c.name, slug: c.slug } },
          subcategories: subcategories.map { |sub| { name: sub.name, slug: sub.slug, category_slug: sub.category&.slug } },
          related: as_cards.call(related),
          popular: as_cards.call(popular),
          categories_popular: products.empty? ? Category.order(:name).limit(5).map { |c| { name: c.name, slug: c.slug } } : []
        }
      end

      render_success(payload)
    end

    def facets
      data = Rails.cache.fetch("catalog/facets", expires_in: 10.minutes) do
        live = Product.active.where(id: Variant.active.select(:product_id))
        prices = Variant.active.joins(:product).merge(Product.active)
        {
          materials: live.where.not(material: [ nil, "" ]).distinct.order(:material).pluck(:material),
          brands: live.where.not(brand: [ nil, "" ]).distinct.order(:brand).pluck(:brand),
          price_range: { min: prices.minimum(:price)&.to_f || 0, max: prices.maximum(:price)&.to_f || 0 }
        }
      end
      render_success(data)
    end

    def show
      # A product without a live variant (no price or stock yet) must not be reachable by direct link either.
      product = Product.active.where(id: Variant.active.select(:product_id)).includes(Product::DETAIL_RELATIONS).find_by(slug: params[:id])
      unless product
        moved = Product.find_by_current_or_old_slug(params[:id].to_s)
        # The storefront follows this to the new URL (SEO 301 equivalent for an SPA).
        # Only redirect to a product that is really on sale and at a different address, never in a loop.
        if moved && moved.slug != params[:id].to_s && moved.active? && moved.variants.active.exists?
          return render_error("This product has moved", status: :moved_permanently, code: "moved", field: moved.slug)
        end

        return render_error("Product not found", status: :not_found, code: "not_found")
      end

      count_view(product)
      render_success(ProductSerializer.new(product))
    end

    def similar_product
      product = Product.active.find_by(slug: params[:product_slug]) || Product.active.find_by(id: params[:product_id])
      return render_success([]) unless product

      products = Product.active
                        .where(subcategory_id: product.subcategory_id)
                        .where.not(id: product.id)
                        .where(id: Variant.in_stock.select(:product_id))
                        .includes(Product::CARD_RELATIONS)
                        .order(rating_average: :desc, created_at: :desc)
                        .limit(4)
      render_success(ActiveModelSerializers::SerializableResource.new(products, each_serializer: ProductCardSerializer).as_json)
    end

    private

    def catalog_version
      Rails.cache.fetch("catalog/version") { Time.current.to_f }
    end

    # One view per visitor per product per hour; crawlers are not counted.
    def count_view(product)
      return if bot_request?

      key = "product_view/#{product.id}/#{Digest::SHA256.hexdigest(request.remote_ip.to_s)[0, 16]}"
      return unless Rails.cache.write(key, true, expires_in: 1.hour, unless_exist: true)

      Product.increment_counter(:views_count, product.id)
    end

    def list_param(key)
      params[key].to_s.split(",").map(&:strip).reject(&:empty?)
    end

    def filtered_scope
      scope = Product.active.where(id: Variant.active.select(:product_id))
      scope = scope.search_by_query(params[:search]) if params[:search].present?

      if (slugs = list_param(:subcategory)).any?
        scope = scope.where(subcategory_id: Subcategory.where(slug: slugs).select(:id))
      end
      if (slugs = list_param(:category)).any?
        scope = scope.where(subcategory_id: Subcategory.where(category_id: Category.where(slug: slugs).select(:id)).select(:id))
      end
      if (materials = list_param(:material).map(&:downcase)).any?
        scope = scope.where("LOWER(products.material) IN (?)", materials)
      end
      if (brands = list_param(:brand).map(&:downcase)).any?
        scope = scope.where("LOWER(products.brand) IN (?)", brands)
      end

      variant_filter = Variant.active
      variant_filter = variant_filter.where("variants.price >= ?", params[:min_price].to_d) if params[:min_price].present?
      variant_filter = variant_filter.where("variants.price <= ?", params[:max_price].to_d) if params[:max_price].present?
      variant_filter = variant_filter.where("variants.stock_quantity > variants.reserved_quantity") if ActiveModel::Type::Boolean.new.cast(params[:in_stock])
      scope = scope.where(id: variant_filter.select(:product_id)) if variant_filter != Variant.active

      scope = scope.where("products.rating_average >= ?", params[:min_rating].to_f) if params[:min_rating].present?
      scope
    end

    def sorted_scope(scope)
      min_price = "(SELECT MIN(v.price) FROM variants v WHERE v.product_id = products.id AND v.deleted_at IS NULL)"
      case params[:sort_by]
      when "low_to_high" then scope.order(Arel.sql("#{min_price} ASC, products.id DESC"))
      when "high_to_low" then scope.order(Arel.sql("#{min_price} DESC, products.id DESC"))
      when "newest" then scope.order(created_at: :desc)
      when "popular" then scope.order(views_count: :desc, created_at: :desc)
      when "top_rated" then scope.order(rating_average: :desc, reviews_count: :desc)
      when "featured" then scope.order(is_featured: :desc, created_at: :desc)
      else
        if params[:search].present?
          scope.order(Arel.sql("#{Product.search_rank_sql(params[:search])} DESC, products.is_featured DESC"))
        else
          scope.order(is_featured: :desc, created_at: :desc)
        end
      end
    end
  end
end
