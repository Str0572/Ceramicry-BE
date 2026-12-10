class Variant < ApplicationRecord
  include AttachmentValidatable

  belongs_to :product
  has_many_attached :product_images
  has_many :cart_items, dependent: :destroy
  has_many :order_items, dependent: :restrict_with_error
  has_many :inventory_reservations, dependent: :destroy
  has_many :stock_movements, dependent: :destroy
  has_many :inventory_alerts, dependent: :destroy

  validates :sku, presence: true, uniqueness: true
  validates :barcode, uniqueness: true, allow_blank: true
  validates :price, presence: true, numericality: { greater_than_or_equal_to: 0 }
  validates :original_price, numericality: { greater_than_or_equal_to: 0 }, allow_nil: true
  validates :cost_price, numericality: { greater_than_or_equal_to: 0 }, allow_nil: true
  validates :weight, numericality: { greater_than: 0 }, allow_nil: true
  validates :length, :breadth, :height, numericality: { greater_than: 0 }, allow_nil: true
  validates :stock_quantity, :reserved_quantity, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :low_stock_threshold, :reorder_threshold, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validate :stock_covers_reserved
  validates_image_attachment :product_images

  scope :active, -> { where(deleted_at: nil) }
  scope :in_stock, -> { active.where("stock_quantity - reserved_quantity > 0") }
  scope :low_stock, -> { active.where("stock_quantity - reserved_quantity > 0 AND stock_quantity - reserved_quantity <= low_stock_threshold") }
  scope :out_of_stock, -> { active.where("stock_quantity - reserved_quantity <= 0") }

  before_save :calculate_discount_percentage
  after_create_commit :record_initial_stock_movement
  after_commit :evaluate_inventory_alerts
  after_commit -> { Rails.cache.write("catalog/version", Time.current.to_f) }

  def available_quantity
    [ stock_quantity.to_i - reserved_quantity.to_i, 0 ].max
  end

  def stock_status
    avail = available_quantity
    return "out_of_stock" if avail <= 0
    return "critical_stock" if avail <= [ low_stock_threshold / 2, 1 ].max
    return "low_stock" if avail <= low_stock_threshold

    "in_stock"
  end

  def calculate_discount_percentage
    if original_price.present? && price.present? && original_price > price
      self.discount_percentage = (((original_price - price) / original_price.to_f) * 100).round
    else
      self.discount_percentage = 0
    end
  end

  def destroy
    if order_items.exists?
      errors.add(:base, "Cannot delete variant tied to orders.")
      throw(:abort)
    else
      update(deleted_at: Time.current)
    end
  end

  def deleted?
    !!deleted_at
  end

  def sellable?
    !deleted? && available_quantity > 0 && product&.active? && !product&.deleted?
  end

  private

  def stock_covers_reserved
    if stock_quantity.to_i < reserved_quantity.to_i
      errors.add(:stock_quantity, "cannot be less than reserved quantity (#{reserved_quantity})")
    end
  end

  def record_initial_stock_movement
    return if stock_quantity.to_i <= 0

    StockMovement.create!(
      variant: self,
      product: product,
      movement_type: "initial_stock",
      quantity_change: stock_quantity,
      previous_stock: 0,
      new_stock: stock_quantity,
      reason: "Initial SKU stock"
    )
  end

  def evaluate_inventory_alerts
    return if deleted?

    InventoryAlertService.evaluate_variant(self)
  end
end
