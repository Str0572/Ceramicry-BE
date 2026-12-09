class OrderStatus < ApplicationRecord
  belongs_to :order
  belongs_to :created_by, polymorphic: true, optional: true

  enum :status, {
    pending: "pending",
    pending_payment: "pending_payment",
    confirmed: "confirmed",
    processing: "processing",
    packed: "packed",
    ready_to_ship: "ready_to_ship",
    shipped: "shipped",
    in_transit: "in_transit",
    out_for_delivery: "out_for_delivery",
    delivered: "delivered",
    payment_failed: "payment_failed",
    cancelled: "cancelled",
    delivery_failed: "delivery_failed",
    ndr_pending: "ndr_pending",
    rto_initiated: "rto_initiated",
    rto_in_transit: "rto_in_transit",
    rto_delivered: "rto_delivered",
    return_requested: "return_requested",
    return_approved: "return_approved",
    return_rejected: "return_rejected",
    returned: "returned",
    refund_pending: "refund_pending",
    refund_initiated: "refund_initiated",
    refunded: "refunded"
  }

  validates :status, presence: true

  scope :recent, -> { order(created_at: :desc) }
  scope :by_status, ->(status) { where(status: status) }

  MILESTONES = [
    { key: "pending", name: "Ordered", explanation: "We have received your order.", index: 0 },
    { key: "confirmed", name: "Confirmed", explanation: "Your order has been confirmed.", index: 1 },
    { key: "processing", name: "Packed", explanation: "Your items are being packed.", index: 2 },
    { key: "shipped", name: "Shipped", explanation: "Your order has shipped!", index: 3 },
    { key: "out_for_delivery", name: "Out for Delivery", explanation: "Your order is out for delivery.", index: 4 },
    { key: "delivered", name: "Delivered", explanation: "Order delivered. We hope you enjoy!", index: 5 },
    { key: "cancelled", name: "Cancelled", explanation: "This order was cancelled.", index: 6 },
    { key: "returned", name: "Returned", explanation: "Order returned. Refund will be processed.", index: 7 },
    { key: "refunded", name: "Refunded", explanation: "Order returned successfully. Refund is in processing.", index: 8 }
  ].freeze

  def self.milestone_for(status)
    MILESTONES.find { |m| m[:key] == status }
  end

  def step_index
    self.class.milestone_for(status)&.dig(:index)
  end

  def user_message
    self.class.milestone_for(status)&.dig(:explanation) || status_display
  end

  def milestone_name
    self.class.milestone_for(status)&.dig(:name) || status_display
  end

  def status_display
    status.humanize
  end

  def created_by_name
    return "System" unless created_by

    created_by.try(:full_name) || created_by.try(:email) || "System"
  end

  def created_at_time
    created_at.strftime("%B %d, %Y at %I:%M %p")
  end
end
