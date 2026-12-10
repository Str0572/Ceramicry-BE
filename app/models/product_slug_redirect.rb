class ProductSlugRedirect < ApplicationRecord
  belongs_to :product
  validates :old_slug, presence: true, uniqueness: true
end
