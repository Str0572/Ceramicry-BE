class Product < ApplicationRecord
  belongs_to :subcategory
  has_one :category, through: :subcategory
  has_many :product_features, dependent: :destroy, inverse_of: :product
  has_many :product_specifications, dependent: :destroy, inverse_of: :product
  has_many :product_includes, dependent: :destroy, inverse_of: :product

  accepts_nested_attributes_for :product_features, allow_destroy: true, reject_if: :all_blank
  accepts_nested_attributes_for :product_specifications, allow_destroy: true, reject_if: :all_blank
  accepts_nested_attributes_for :product_includes, allow_destroy: true, reject_if: :all_blank

  has_many :variants, dependent: :destroy
  has_many :cart_items, dependent: :destroy
  # Order history must never be deleted with a product.
  has_many :order_items, dependent: :restrict_with_error
  has_many :slug_redirects, class_name: "ProductSlugRedirect", dependent: :delete_all
  has_many :reviews, dependent: :destroy
  has_many :recently_viewed_products, dependent: :destroy
  has_many :stock_movements, dependent: :destroy

  validates :name, presence: true, length: { maximum: 200 }
  validates :slug, presence: true, uniqueness: true
  validates :sku, presence: true, uniqueness: true
  validates :material, presence: true
  validates :pieces_count, numericality: { only_integer: true, greater_than: 0 }
  validates :tax_rate, numericality: { greater_than_or_equal_to: 0, less_than_or_equal_to: 28 }
  validates :hsn_code, presence: true, format: { with: /\A[0-9]{4,8}\z/, message: "must be 4 to 8 digits" }
  validates :processing_days, numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than_or_equal_to: 30 }

  scope :featured, -> { where(is_featured: true) }
  scope :new_arrivals, -> { where("created_at >= ?", 30.days.ago) }
  scope :active, -> { where(deleted_at: nil, active: true) }
  scope :inactive_only, -> { where(deleted_at: nil, active: false) }
  scope :deleted_only, -> { where.not(deleted_at: nil) }

  CARD_RELATIONS = [ { subcategory: :category }, { variants: { product_images_attachments: :blob } } ].freeze
  DETAIL_RELATIONS = [
    :product_features, :product_specifications, :product_includes,
    { subcategory: :category }, { variants: { product_images_attachments: :blob } }
  ].freeze

  before_validation :set_slug, on: :create
  before_update :remember_old_slug, if: :will_save_change_to_slug?
  after_commit :invalidate_catalog_cache

  def to_param
    slug
  end

  def average_rating
    rating_average.to_f
  end

  def review_count
    reviews_count.to_i
  end

  def refresh_rating_cache!
    visible = reviews.where(hidden: false)
    update_columns(rating_average: (visible.average(:rating) || 0).round(2), reviews_count: visible.count)
  end

  # Finds a product by its current slug, or by a slug it used to have (for 301 redirects).
  def self.find_by_current_or_old_slug(slug)
    active.find_by(slug: slug) || ProductSlugRedirect.find_by(old_slug: slug)&.product&.then { |p| p.active? && !p.deleted? ? p : nil }
  end

  def total_stock
    if variants.loaded?
      variants.reject(&:deleted?).sum(&:available_quantity)
    else
      variants.active.sum("GREATEST(stock_quantity - reserved_quantity, 0)")
    end
  end

  def destroy
    if order_items.exists?
      errors.add(:base, "Cannot delete a product in existing orders.")
      throw(:abort)
    else
      update(deleted_at: Time.current, active: false)
    end
  end

  def deleted?
    !!deleted_at
  end

  def sellable?
    return false if deleted? || !active?

    if variants.loaded?
      variants.any? { |v| !v.deleted? && v.available_quantity > 0 }
    else
      variants.active.where("stock_quantity > reserved_quantity").exists?
    end
  end

  # Full-text search on the stored, GIN-indexed search_vector plus trigram matching on the
  # (small) category tables. Prefix matching lets "din" find "dinner set".
  def self.search_by_query(raw_query)
    q = raw_query.to_s.strip.first(100)
    return all if q.blank?
    return none if q.downcase.scan(/[\p{L}\p{N}]+/).empty?

    # The shopper's own words, plus equivalent shop words ("plate" also finds "thali" and "dish").
    relation = unscoped.where(search_clause(q))
    SearchSynonyms.alternates(q).each do |alt|
      relation = relation.or(unscoped.where(search_clause(alt)))
    end
    where(id: relation.select(:id))
  end

  def self.search_clause(q)
    terms = q.downcase.scan(/[\p{L}\p{N}]+/)
    prefix_query = terms.map { |t| "#{t}:*" }.join(" & ")
    like = "%#{sanitize_sql_like(q.downcase)}%"
    subs = Subcategory.joins(:category)
                      .where("subcategories.name ILIKE :like OR categories.name ILIKE :like OR similarity(subcategories.name, :q) > 0.4 OR similarity(categories.name, :q) > 0.4", like: like, q: q)
                      .select(:id)

    sanitize_sql_array([
      "products.search_vector @@ to_tsquery('simple', ?) OR products.search_vector @@ websearch_to_tsquery('english', ?) " \
      "OR products.name % ? OR products.subcategory_id IN (#{subs.to_sql})",
      prefix_query, q, q
    ])
  end

  def self.search_rank_sql(raw_query)
    q = raw_query.to_s.strip.first(100)
    prefix = q.downcase.scan(/[\p{L}\p{N}]+/).map { |t| "#{t}:*" }.join(" & ")
    return sanitize_sql_array([ "similarity(products.name, ?)", q ]) if prefix.blank?

    sanitize_sql_array([ "ts_rank(products.search_vector, to_tsquery('simple', ?)) + similarity(products.name, ?)", prefix, q ])
  end

  private

  # Slugs are set once and never change with the name, so shared links and search results keep working.
  # If an admin edits the slug on purpose, the old one keeps redirecting.
  def set_slug
    return if name.blank? || slug.present?

    base_slug = name.to_s.parameterize
    candidate = base_slug
    counter = 2
    while Product.where.not(id: id).exists?(slug: candidate)
      candidate = "#{base_slug}-#{counter}"
      counter += 1
    end
    self.slug = candidate
  end

  def remember_old_slug
    old = slug_in_database
    return if old.blank?

    ProductSlugRedirect.where(old_slug: slug).delete_all
    ProductSlugRedirect.find_or_create_by!(old_slug: old) { |r| r.product_id = id }
  end

  def invalidate_catalog_cache
    Rails.cache.delete("catalog/featured_products")
    Rails.cache.delete("catalog/facets")
    Rails.cache.write("catalog/version", Time.current.to_f)
  end
end
