class RecommendationSection < ApplicationRecord
  TYPES = %w[
    related
    similar
    frequently_bought_together
    customers_also_viewed
    popular
    trending
    recently_viewed
    category_based
    best_selling
  ].freeze

  validates :key, presence: true, uniqueness: true, inclusion: { in: TYPES }
  validates :title, presence: true
  validates :display_limit, numericality: { only_integer: true, greater_than: 0, less_than_or_equal_to: 24 }
  validates :priority, numericality: { only_integer: true, greater_than_or_equal_to: 0 }

  scope :enabled, -> { where(enabled: true).order(priority: :asc, id: :asc) }
  scope :for_home, -> { enabled.where(show_on_home: true) }

  def self.seed_defaults!
    defaults = [
      { key: "best_selling", title: "Best Sellers", display_limit: 8, priority: 1, show_on_home: true },
      { key: "trending", title: "Trending Now", display_limit: 8, priority: 2, show_on_home: true },
      { key: "popular", title: "Popular Ceramic Pieces", display_limit: 8, priority: 3, show_on_home: true },
      { key: "recently_viewed", title: "Inspired by Your Browsing", display_limit: 8, priority: 4, show_on_home: true },
      { key: "category_based", title: "Explore by Category", display_limit: 8, priority: 5, show_on_home: true },
      { key: "related", title: "Related Products", display_limit: 8, priority: 6, show_on_home: false },
      { key: "similar", title: "Similar Products", display_limit: 8, priority: 7, show_on_home: false },
      { key: "frequently_bought_together", title: "Frequently Bought Together", display_limit: 4, priority: 8, show_on_home: false },
      { key: "customers_also_viewed", title: "Customers Also Viewed", display_limit: 8, priority: 9, show_on_home: false }
    ]

    defaults.each do |attrs|
      find_or_create_by!(key: attrs[:key]) do |section|
        section.assign_attributes(attrs.merge(enabled: true))
      end
    end
  end
end
