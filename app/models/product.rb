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
  has_many :order_items, dependent: :destroy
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

  before_validation :set_slug, on: [:create, :update]
  after_commit :invalidate_catalog_cache

  def to_param
    slug
  end

  def average_rating
    if reviews.loaded?
      visible = reviews.reject(&:hidden?)
      return 0 if visible.empty?

      (visible.sum(&:rating).to_f / visible.size).round(1)
    else
      reviews.where(hidden: false).average(:rating)&.round(1) || 0
    end
  end

  def review_count
    if reviews.loaded?
      reviews.count { |r| !r.hidden? }
    else
      reviews.where(hidden: false).count
    end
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

  def self.search_by_query(raw_query)
    q = raw_query.to_s.strip
    return all if q.blank?

    sanitized_like = "%#{sanitize_sql_like(q.downcase)}%"
    terms = q.downcase.split(/\s+/).reject(&:blank?)
    prefix_tsquery = terms.map { |t| "#{t.gsub(/[^a-z0-9]/i, '')}:*" }.reject { |t| t == ":*" }.join(" & ")

    ts_vector_sql = <<~SQL.squish
      to_tsvector(
        'english',
        coalesce(products.name, '') || ' ' ||
        coalesce(products.brand, '') || ' ' ||
        coalesce(products.material, '') || ' ' ||
        coalesce(products.sku, '') || ' ' ||
        coalesce(products.description, '') || ' ' ||
        coalesce(subcategories.name, '') || ' ' ||
        coalesce(categories.name, '')
      )
    SQL

    where_clauses = [
      "LOWER(products.name) LIKE :like_q",
      "LOWER(products.brand) LIKE :like_q",
      "LOWER(products.material) LIKE :like_q",
      "LOWER(products.sku) LIKE :like_q",
      "LOWER(products.description) LIKE :like_q",
      "LOWER(subcategories.name) LIKE :like_q",
      "LOWER(categories.name) LIKE :like_q",
      "word_similarity(LOWER(:raw_q), LOWER(products.name)) > 0.4",
      "word_similarity(LOWER(:raw_q), LOWER(products.material)) > 0.4",
      "word_similarity(LOWER(:raw_q), LOWER(coalesce(products.brand, ''))) > 0.45",
      "word_similarity(LOWER(:raw_q), LOWER(subcategories.name)) > 0.45",
      "word_similarity(LOWER(:raw_q), LOWER(categories.name)) > 0.45",
      "#{ts_vector_sql} @@ websearch_to_tsquery('english', :raw_q)"
    ]

    binds = { like_q: sanitized_like, raw_q: q }
    if prefix_tsquery.present?
      where_clauses << "#{ts_vector_sql} @@ to_tsquery('english', :prefix_q)"
      binds[:prefix_q] = prefix_tsquery
    end

    joins(subcategory: :category)
      .where(where_clauses.join(" OR "), binds)
  end

  private

  def set_slug
    return if name.blank?
    return if slug.present? && !name_changed?

    base_slug = name.to_s.parameterize
    candidate = base_slug
    counter = 2
    while Product.where.not(id: id).exists?(slug: candidate)
      candidate = "#{base_slug}-#{counter}"
      counter += 1
    end
    self.slug = candidate
  end

  def invalidate_catalog_cache
    Rails.cache.delete("catalog/featured_products")
    Rails.cache.delete("catalog/facets")
  end
end
