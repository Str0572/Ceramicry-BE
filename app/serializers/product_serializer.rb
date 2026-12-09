class ProductSerializer < ActiveModel::Serializer
  attributes :id, :name, :slug, :sku, :hsn_code, :tax_category, :tax_inclusive, :processing_days,
             :description, :tax_rate, :average_rating, :review_count, :active,
             :material, :pieces_count, :brand, :is_featured, :is_new, :views_count,
             :features, :specifications, :whats_included, :tags

  has_many :variants, serializer: VariantSerializer
  belongs_to :subcategory

  def variants
    object.variants.reject(&:deleted?)
  end

  def features
    object.product_features.map(&:name)
  end

  def specifications
    object.product_specifications.each_with_object({}) do |spec, hash|
      hash[spec.key] = spec.value
    end
  end

  def whats_included
    object.product_includes.map(&:item)
  end
end
