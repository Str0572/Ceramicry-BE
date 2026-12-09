class MarketingCampaign < ApplicationRecord
  TYPES = %w[banner flash_sale seasonal email_promo].freeze

  belongs_to :offer, optional: true

  validates :title, :slug, presence: true
  validates :slug, uniqueness: true
  validates :campaign_type, inclusion: { in: TYPES }

  before_validation :set_slug

  scope :currently_active, -> {
    now = Time.current
    where(active: true)
      .where("starts_at IS NULL OR starts_at <= ?", now)
      .where("ends_at IS NULL OR ends_at >= ?", now)
      .order(created_at: :desc)
  }

  def attributed_orders
    Order.where(marketing_campaign_id: id).where.not(status: "cancelled")
  end

  private

  def set_slug
    return if title.blank?
    return if slug.present? && !title_changed?

    base = title.to_s.parameterize
    candidate = base
    n = 2
    while MarketingCampaign.where.not(id: id).exists?(slug: candidate)
      candidate = "#{base}-#{n}"
      n += 1
    end
    self.slug = candidate
  end
end
