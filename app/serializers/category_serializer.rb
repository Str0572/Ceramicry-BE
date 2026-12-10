class CategorySerializer < ActiveModel::Serializer
  attributes :id, :name, :slug, :description, :icon, :subcategories

  def icon
    object.cat_icon.attached? ? ImageUrl.for(object.cat_icon, width: 200) : nil
  end

  def subcategories
    object.subcategories.sort_by(&:name).map do |s|
      { id: s.id, name: s.name, slug: s.slug, icon: s.img_icon.attached? ? ImageUrl.for(s.img_icon, width: 400) : nil }
    end
  end
end
