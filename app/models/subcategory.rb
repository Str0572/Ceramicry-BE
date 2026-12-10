class Subcategory < ApplicationRecord
  include AttachmentValidatable

  belongs_to :category
  has_many :products, dependent: :nullify
  has_one_attached :img_icon

  validates :name, presence: true, uniqueness: { scope: :category_id }
  validates :slug, presence: true, uniqueness: true
  validates_image_attachment :img_icon

  before_validation :set_slug, on: [ :create, :update ]
  before_destroy :check_for_products
  after_commit :invalidate_catalog_cache

  def to_param
    slug
  end

  private

  def set_slug
    self.slug = name.to_s.parameterize if name.present?
  end

  def check_for_products
    if products.exists?
      errors.add(:base, "Cannot delete subcategory with products.")
      throw(:abort)
    end
  end

  def invalidate_catalog_cache
    Rails.cache.delete("catalog/categories")
    Rails.cache.delete("catalog/all_subcategories")
    Rails.cache.delete("catalog/facets")
  end
end
