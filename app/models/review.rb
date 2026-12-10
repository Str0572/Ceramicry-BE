class Review < ApplicationRecord
  include AttachmentValidatable

  MAX_IMAGES = 5

  belongs_to :account
  belongs_to :product
  has_many_attached :images

  validates_image_attachment :images
  validate :image_count_limit
  after_commit :refresh_product_rating

  validates :title, presence: true, length: { maximum: 80 }
  validates :comment, presence: true, length: { minimum: 5 }
  validates :rating, presence: true, inclusion: { in: 1..5 }

  validates :account_id, uniqueness: { scope: :product_id, message: "can only review each product once" }

  before_save :check_for_spam

  def check_for_spam
    if comment&.downcase&.include?("spam")
      errors.add(:comment, "contains inappropriate content")
      throw(:abort)
    end
  end

  def hide!
    update(hidden: true)
  end

  def restore!
    update(hidden: false)
  end

  def image_count_limit
    errors.add(:images, "can include at most #{MAX_IMAGES} photos") if images.attached? && images.size > MAX_IMAGES
  end

  def refresh_product_rating
    product&.refresh_rating_cache!
    Rails.cache.write("catalog/version", Time.current.to_f)
  end

  def formatted_date
    created_at.strftime("%B %d, %Y")
  end
end
