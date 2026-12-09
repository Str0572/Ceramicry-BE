class StockMovement < ApplicationRecord
  MOVEMENT_TYPES = %w[
    initial_stock
    stock_added
    stock_reduced
    order_deduction
    cancellation_restoration
    return_restock
    damaged
    defective
    manual_adjustment
  ].freeze

  belongs_to :variant
  belongs_to :product
  belongs_to :order, optional: true
  belongs_to :actor, polymorphic: true, optional: true

  validates :movement_type, presence: true, inclusion: { in: MOVEMENT_TYPES }
  validates :quantity_change, :previous_stock, :new_stock, numericality: { only_integer: true }
  validates :reason, presence: true

  scope :recent, -> { order(created_at: :desc) }

  before_update { raise ActiveRecord::ReadOnlyRecord, "StockMovement records are immutable" }
  before_destroy { raise ActiveRecord::ReadOnlyRecord, "StockMovement records cannot be deleted" }

  def actor_name
    return "System" unless actor
    actor.try(:full_name) || actor.try(:email) || "System"
  end
end
