class RecommendationEngine
  def self.home_sections(account: nil, guest_token: nil)
    RecommendationSection.seed_defaults! if RecommendationSection.none?

    RecommendationSection.for_home.map do |section|
      products = fetch_for_type(
        type: section.key,
        limit: section.display_limit,
        account: account,
        guest_token: guest_token,
        section: section
      )
      next if products.empty?

      {
        key: section.key,
        title: section.title,
        products: products
      }
    end.compact
  end

  def self.for_product(product:, type: "related", limit: 8, account: nil, guest_token: nil)
    section = RecommendationSection.find_by(key: type.to_s)
    return [] if section && !section.enabled?

    effective_limit = [limit.to_i.positive? ? limit.to_i : (section&.display_limit || 8), 24].min
    fetch_for_type(
      type: type.to_s,
      product: product,
      limit: effective_limit,
      account: account,
      guest_token: guest_token,
      section: section
    )
  end

  def self.fetch_for_type(type:, product: nil, limit: 8, account: nil, guest_token: nil, section: nil)
    manual_ids = Array(section&.manual_product_ids).map(&:to_i).reject(&:zero?)
    exclude_id = product&.id

    ids = if personalized_type?(type)
            compute_product_ids(type: type, product: product, limit: limit, account: account, guest_token: guest_token, exclude_id: exclude_id)
          else
            cache_key = "recs/v1/#{type}/#{exclude_id || 'all'}/#{limit}"
            Rails.cache.fetch(cache_key, expires_in: 10.minutes) do
              compute_product_ids(type: type, product: product, limit: limit, account: nil, guest_token: nil, exclude_id: exclude_id)
            end
          end

    combined_ids = (manual_ids + ids).uniq
    combined_ids.delete(exclude_id) if exclude_id
    combined_ids = combined_ids.first(limit)
    return [] if combined_ids.empty?

    products_by_id = sellable_base_scope.includes(product_relations).where(id: combined_ids).index_by(&:id)
    combined_ids.filter_map { |pid| products_by_id[pid] }
  end

  def self.personalized_type?(type)
    %w[recently_viewed].include?(type.to_s)
  end

  def self.sellable_base_scope
    Product.active.where(
      id: Variant.active.where("stock_quantity > reserved_quantity").select(:product_id)
    )
  end

  def self.compute_product_ids(type:, product:, limit:, account:, guest_token:, exclude_id:)
    base = sellable_base_scope
    base = base.where.not(id: exclude_id) if exclude_id

    case type.to_s
    when "similar"
      if product
        same_sub = base.where(subcategory_id: product.subcategory_id).order(is_featured: :desc, views_count: :desc).limit(limit).pluck(:id)
        return fill_remaining(same_sub, base, limit)
      end
      base.order(is_featured: :desc, views_count: :desc).limit(limit).pluck(:id)

    when "related"
      if product
        cat_id = product.subcategory&.category_id
        rel = base.joins(:subcategory)
                  .where("subcategories.category_id = ? OR LOWER(products.material) = ?", cat_id, product.material.to_s.downcase)
                  .order(Arel.sql("CASE WHEN products.subcategory_id = #{product.subcategory_id.to_i} THEN 0 ELSE 1 END, products.views_count DESC"))
                  .limit(limit)
                  .pluck(:id)
        return fill_remaining(rel, base, limit)
      end
      base.order(is_featured: :desc, views_count: :desc).limit(limit).pluck(:id)

    when "frequently_bought_together"
      if product
        co_order_ids = OrderItem.where(order_id: OrderItem.where(product_id: product.id).select(:order_id))
                                .where.not(product_id: product.id)
                                .group(:product_id)
                                .order(Arel.sql("COUNT(*) DESC"))
                                .limit(limit)
                                .pluck(:product_id)
        valid_co = base.where(id: co_order_ids).pluck(:id)
        ordered_co = co_order_ids.select { |id| valid_co.include?(id) }
        return fill_remaining(ordered_co, base.joins(:subcategory).where(subcategories: { category_id: product.subcategory&.category_id }), limit)
      end
      base.order(views_count: :desc).limit(limit).pluck(:id)

    when "customers_also_viewed"
      if product
        viewer_accounts = RecentlyViewedProduct.where(product_id: product.id).where.not(account_id: nil).select(:account_id)
        co_viewed_ids = RecentlyViewedProduct.where(account_id: viewer_accounts)
                                             .where.not(product_id: product.id)
                                             .group(:product_id)
                                             .order(Arel.sql("COUNT(*) DESC"))
                                             .limit(limit)
                                             .pluck(:product_id)
        valid_ids = base.where(id: co_viewed_ids).pluck(:id)
        ordered = co_viewed_ids.select { |id| valid_ids.include?(id) }
        return fill_remaining(ordered, base, limit)
      end
      base.order(views_count: :desc).limit(limit).pluck(:id)

    when "best_selling"
      sold_ids = OrderItem.joins(:order)
                          .where.not(orders: { status: %w[cancelled payment_failed] })
                          .group(:product_id)
                          .order(Arel.sql("SUM(order_items.quantity) DESC"))
                          .limit(limit * 2)
                          .pluck(:product_id)
      valid_ids = base.where(id: sold_ids).pluck(:id)
      ordered = sold_ids.select { |id| valid_ids.include?(id) }.first(limit)
      fill_remaining(ordered, base.order(is_featured: :desc, views_count: :desc), limit)

    when "trending"
      recent_sold = OrderItem.joins(:order)
                             .where("orders.created_at >= ?", 14.days.ago)
                             .where.not(orders: { status: %w[cancelled payment_failed] })
                             .group(:product_id)
                             .order(Arel.sql("SUM(order_items.quantity) DESC"))
                             .limit(limit * 2)
                             .pluck(:product_id)
      valid_ids = base.where(id: recent_sold).pluck(:id)
      ordered = recent_sold.select { |id| valid_ids.include?(id) }.first(limit)
      fill_remaining(ordered, base.order(views_count: :desc, created_at: :desc), limit)

    when "popular"
      base.order(views_count: :desc, is_featured: :desc).limit(limit).pluck(:id)

    when "category_based"
      if product
        cat_ids = base.joins(:subcategory).where(subcategories: { category_id: product.subcategory&.category_id }).order(views_count: :desc).limit(limit).pluck(:id)
        return fill_remaining(cat_ids, base, limit)
      end
      base.order(is_featured: :desc, created_at: :desc).limit(limit).pluck(:id)

    when "recently_viewed"
      history_scope = if account
                        RecentlyViewedProduct.where(account_id: account.id)
                      elsif guest_token.present?
                        RecentlyViewedProduct.where(guest_token: guest_token.to_s)
                      else
                        RecentlyViewedProduct.none
                      end
      viewed_product_ids = history_scope.recent_first.limit(10).pluck(:product_id)
      if viewed_product_ids.any?
        cat_ids = Product.joins(:subcategory).where(id: viewed_product_ids).pluck("subcategories.category_id").uniq
        rec_ids = base.joins(:subcategory)
                      .where(subcategories: { category_id: cat_ids })
                      .where.not(id: viewed_product_ids)
                      .order(views_count: :desc)
                      .limit(limit)
                      .pluck(:id)
        return fill_remaining(rec_ids, base.where.not(id: viewed_product_ids), limit)
      end
      base.order(is_featured: :desc, views_count: :desc).limit(limit).pluck(:id)

    else
      base.order(is_featured: :desc, views_count: :desc).limit(limit).pluck(:id)
    end
  end

  def self.fill_remaining(existing_ids, fallback_scope, limit)
    return existing_ids.first(limit) if existing_ids.size >= limit

    needed = limit - existing_ids.size
    extra_ids = fallback_scope.where.not(id: existing_ids).limit(needed).pluck(:id)
    (existing_ids + extra_ids).uniq.first(limit)
  end

  def self.product_relations
    [
      :product_features,
      :product_specifications,
      :product_includes,
      { reviews: :account },
      { subcategory: :category },
      { variants: { product_images_attachments: :blob } }
    ]
  end
end
