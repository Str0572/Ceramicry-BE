class Category < ApplicationRecord
  include AttachmentValidatable

  has_many :subcategories, dependent: :destroy
  has_many :products, through: :subcategories
  has_one_attached :cat_icon

  validates :name, presence: true, uniqueness: true
  validates :slug, presence: true, uniqueness: true
  validates_image_attachment :cat_icon

  before_validation :set_slug, on: [ :create, :update ]
  before_destroy :check_for_products
  after_commit :invalidate_catalog_cache

  def check_for_products
    if subcategories.joins(:products).exists? || products.exists?
      errors.add(:base, "Cannot delete category with products.")
      throw(:abort)
    end
  end

  def to_param
    slug
  end

  private

  def set_slug
    self.slug = name.to_s.parameterize if name.present?
  end

  def invalidate_catalog_cache
    Rails.cache.delete("catalog/categories")
    Rails.cache.delete("catalog/all_subcategories")
    Rails.cache.delete("catalog/facets")
  end
end
