class OfferUsage < ApplicationRecord
  belongs_to :account
  belongs_to :offer, counter_cache: true
  belongs_to :order, optional: true

  validate :within_per_customer_limit, on: :create

  before_validation :set_used_at

  private

  def set_used_at
    self.used_at ||= Time.current
  end

  def within_per_customer_limit
    return unless offer && account

    limit = [ offer.per_customer_limit.to_i, 1 ].max
    used = OfferUsage.where(offer_id: offer_id, account_id: account_id).count
    errors.add(:base, "You have reached the usage limit for this coupon") if used >= limit
  end
end
