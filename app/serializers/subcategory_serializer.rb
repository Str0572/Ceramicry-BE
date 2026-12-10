class SubcategorySerializer < ActiveModel::Serializer
  attributes :id, :name, :slug, :description, :product_count, :img_icon, :category

  def img_icon
    object.img_icon.attached? ? ImageUrl.for(object.img_icon, width: 400) : nil
  end

  def product_count
    counts = instance_options[:product_counts]
    counts ? counts[object.id].to_i : object.products.active.count
  end

  def category
    cat = object.category
    cat ? { id: cat.id, name: cat.name, slug: cat.slug } : nil
  end
end
