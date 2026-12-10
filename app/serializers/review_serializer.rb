class ReviewSerializer < ActiveModel::Serializer
  attributes :id, :title, :comment, :rating, :verified, :author, :date, :images

  # Public reviews show "Rahul S." rather than the customer's full name.
  def author
    name = object.account&.full_name.to_s.strip
    return "Customer" if name.blank? || name == "Deleted User"

    first, *rest = name.split(/\s+/)
    rest.any? ? "#{first} #{rest.last[0].upcase}." : first
  end

  def date
    object.created_at.strftime("%B %d, %Y")
  end

  def images
    return [] unless object.images.attached?

    object.images.map { |img| ImageUrl.for(img, width: 800) }
  end
end
