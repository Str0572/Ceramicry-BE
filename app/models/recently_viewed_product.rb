class RecentlyViewedProduct < ApplicationRecord
  belongs_to :account, optional: true
  belongs_to :product

  validates :viewed_at, presence: true
  validate :owner_present

  scope :recent_first, -> { order(viewed_at: :desc) }
  scope :available_products, -> {
    where(
      product_id: Product.active
                         .where(id: Variant.active.select(:product_id))
                         .select(:id)
    )
  }

  def self.record_view!(product:, account: nil, guest_token: nil)
    return nil if product.nil? || product.deleted? || !product.active?
    return nil if account.nil? && guest_token.blank?

    now = Time.current
    if account
      record = find_or_initialize_by(account_id: account.id, product_id: product.id)
      record.guest_token = nil
    else
      record = find_or_initialize_by(guest_token: guest_token.to_s, product_id: product.id)
    end
    record.viewed_at = now
    record.save!
    cleanup_excess!(account: account, guest_token: guest_token)
    record
  end

  def self.merge_guest_history!(guest_token:, account:)
    return 0 if guest_token.blank? || account.nil?

    merged = 0
    guest_records = where(guest_token: guest_token.to_s, account_id: nil).order(viewed_at: :desc)
    transaction do
      guest_records.find_each do |guest_rec|
        existing = find_by(account_id: account.id, product_id: guest_rec.product_id)
        if existing
          existing.update!(viewed_at: [ existing.viewed_at, guest_rec.viewed_at ].max)
          guest_rec.destroy!
        else
          guest_rec.update!(account_id: account.id, guest_token: nil)
        end
        merged += 1
      end
      cleanup_excess!(account: account)
    end
    merged
  end

  def self.cleanup_excess!(account: nil, guest_token: nil, max_items: 30)
    scope = account ? where(account_id: account.id) : where(guest_token: guest_token.to_s)
    ids_to_keep = scope.order(viewed_at: :desc).limit(max_items).pluck(:id)
    scope.where.not(id: ids_to_keep).delete_all if ids_to_keep.size >= max_items
  end

  private

  def owner_present
    if account_id.blank? && guest_token.blank?
      errors.add(:base, "Either account or guest token is required")
    end
  end
end
