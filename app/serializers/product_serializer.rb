class ProductSerializer < ActiveModel::Serializer
  attributes :id, :name, :slug, :sku, :hsn_code, :tax_category, :tax_inclusive, :processing_days,
             :description, :tax_rate, :average_rating, :review_count, :active,
             :material, :pieces_count, :brand, :is_featured, :is_new,
             :features, :specifications, :whats_included, :tags

  attribute :category
  attribute :subcategory

  has_many :variants, serializer: VariantSerializer

  def average_rating
    object.rating_average.to_f
  end

  def review_count
    object.reviews_count.to_i
  end

  def category
    cat = object.subcategory&.category
    cat ? { id: cat.id, name: cat.name, slug: cat.slug } : nil
  end

  def subcategory
    sub = object.subcategory
    sub ? { id: sub.id, name: sub.name, slug: sub.slug } : nil
  end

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
