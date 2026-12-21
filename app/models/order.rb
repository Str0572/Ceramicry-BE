class Order < ApplicationRecord
  include AttachmentValidatable

  belongs_to :account
  belongs_to :shipping_address, class_name: "Address"
  belongs_to :billing_address, class_name: "Address"
  belongs_to :offer, optional: true
  belongs_to :marketing_campaign, optional: true

  has_many :order_items, dependent: :destroy
  has_many :order_statuses, dependent: :destroy
  has_many :order_activities, dependent: :destroy
  has_many :products, through: :order_items
  has_one :shiprocket_shipment, dependent: :destroy
  has_many :shipments, dependent: :destroy
  has_many :shipment_tracking_events, dependent: :destroy
  has_many :ndr_records, dependent: :destroy
  has_many :rto_inspections, dependent: :destroy
  has_many :shiprocket_integration_logs, dependent: :nullify
  has_many :return_requests, dependent: :destroy
  has_many :payment_transactions, dependent: :destroy
  has_many :refunds, dependent: :destroy
  has_one :cod_collection, dependent: :destroy
  has_many :credit_notes, dependent: :destroy
  has_many :inventory_reservations, dependent: :destroy
  has_many :stock_movements, dependent: :nullify
  has_many :support_tickets, dependent: :nullify
  has_one_attached :proof_of_delivery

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

  enum :payment_status, {
    payment_pending: "pending",
    paid: "paid",
    failed: "failed",
    payment_refunded: "refunded",
    partially_refunded: "partially_refunded"
  }

  enum :payment_method, {
    cash_on_delivery: "cash_on_delivery",
    online_payment: "online_payment"
  }

  validates :order_number, presence: true, uniqueness: true
  validates :subtotal, :tax_amount, :shipping_amount, :discount_amount, :total_amount,
            presence: true, numericality: { greater_than_or_equal_to: 0 }
  validates :status, inclusion: { in: statuses.keys }
  validates :payment_status, inclusion: { in: payment_statuses.keys }
  validates :payment_method, inclusion: { in: payment_methods.keys }, allow_nil: true
  validates_image_attachment :proof_of_delivery

  # Statuses at which goods have left the warehouse: the GST tax invoice is issued here (time of supply).
  INVOICE_STATUSES = %w[shipped in_transit out_for_delivery delivered].freeze

  before_validation :assign_order_number, on: :create, unless: -> { order_number.present? }
  after_create :create_initial_status
  before_save :set_default_estimated_delivery

  scope :recent, -> { order(created_at: :desc) }
  scope :by_status, ->(status) { where(status: status) }
  scope :by_payment_status, ->(payment_status) { where(payment_status: payment_status) }

  def to_param
    order_number
  end

  def self.generate_order_number
    "ORD#{Time.current.strftime('%y%m%d')}#{SecureRandom.alphanumeric(6).upcase}"
  end

  def can_be_cancelled?
    %w[pending pending_payment confirmed processing packed ready_to_ship payment_failed].include?(status)
  end

  def can_be_edited_before_dispatch?
    %w[pending pending_payment confirmed processing].include?(status)
  end

  def can_be_refunded?
    %w[delivered returned cancelled rto_delivered return_approved refund_pending].include?(status) &&
      %w[paid partially_refunded].include?(payment_status)
  end

  def can_be_shipped?
    %w[confirmed processing packed ready_to_ship].include?(status)
  end

  def can_be_delivered?
    %w[shipped in_transit out_for_delivery delivery_failed ndr_pending].include?(status)
  end

  def can_be_returned?
    delivered_at.present? && delivered_at >= 7.days.ago && %w[delivered return_rejected].include?(status)
  end

  def refund_due_on_cancel?
    online_payment? && %w[paid partially_refunded].include?(payment_status)
  end

  def invoice_available?
    invoice_number.present?
  end

  def reservation_expires_at
    inventory_reservations.select { |r| r.status == "active" }.map(&:expires_at).min
  end

  def active_items
    order_items.select { |i| i.active_quantity.positive? }
  end

  def assign_invoice_number!
    return invoice_number if invoice_number.present?

    with_lock do
      return invoice_number if invoice_number.present?

      num = BusinessSetting.current.allocate_invoice_number!
      update!(invoice_number: num, invoice_issued_at: Time.current)
      log_activity!(activity_type: "invoice_issued", description: "Tax invoice #{num} issued", visible_to_customer: true)
      num
    end
  end

  def generate_delivery_otp!
    return delivery_otp if delivery_otp.present?

    otp = SecureRandom.random_number(100_000..999_999).to_s
    update!(delivery_otp: otp)
    log_activity!(activity_type: "delivery_otp_generated", description: "Delivery verification OTP generated", visible_to_customer: false)
    otp
  end

  # A coupon is only consumed by an order that is still alive: cancelled or unpaid orders give it back.
  def release_offer_usage!
    OfferUsage.where(order_id: id).destroy_all
  end

  # Called when a failed/retried payment finally succeeds so the coupon counts as used again.
  def ensure_offer_usage!
    return if offer_id.blank? || OfferUsage.exists?(order_id: id)

    OfferUsage.new(offer_id: offer_id, account_id: account_id, order_id: id, used_at: Time.current).save(validate: false)
  end

  # A failed order gave its coupon back. Retrying its payment takes the coupon again, and only if the customer
  # has not used it elsewhere in the meantime, so one customer can never use the same coupon twice.
  def reclaim_offer_usage!
    return true if offer_id.blank? || OfferUsage.exists?(order_id: id)
    return false if offer.blank? || offer.usage_exceeded? || offer.customer_limit_exceeded?(account)

    ensure_offer_usage!
    true
  end

  OWNER_ALERT_STATUSES = %w[cancelled delivery_failed ndr_pending rto_initiated rto_delivered].freeze

  # The owner is emailed about the changes that need a decision or an action.
  def alert_owner_of_status!(new_status)
    return unless new_status.to_s.in?(OWNER_ALERT_STATUSES)

    AlertService.notify(
      title: "Order ##{order_number} is #{new_status.to_s.humanize.downcase}",
      message: "Order ##{order_number} (₹#{total_amount}) changed to #{new_status.to_s.humanize.downcase}. Please review it in the admin panel.",
      severity: new_status.to_s == "cancelled" ? "info" : "warning", context: { order_number: order_number }
    )
  end

  MAX_DELIVERY_OTP_ATTEMPTS = 5

  # Creates the delivery code and tells the customer to share it only with the courier at the door.
  def announce_delivery_otp!
    code = generate_delivery_otp!
    NotificationService.notify(
      account: account,
      event_type: "delivery_otp",
      title: "Delivery code for Order ##{order_number}",
      message: "Your order is out for delivery. Share code #{code} with the delivery partner only when you receive the parcel.",
      notifiable: self,
      action_url: "/orders/#{order_number}",
      idempotency_key: "delivery_otp_#{id}",
      send_email: false
    )
    # The code is a delivery confirmation, so it is always emailed whatever the marketing preferences are.
    if account&.email.present?
      NotificationMailer.otp_notification(
        account.email,
        "Delivery OTP - Order ##{order_number}",
        "Your order ##{order_number} is out for delivery. Please share the OTP below with the delivery partner only after you have received your parcel.",
        code,
        footnote: "Do not share this OTP before the parcel is in your hands."
      ).deliver_later
    end
  rescue => e
    Rails.logger.error("[DeliveryOtp] #{order_number}: #{e.message}")
  end


  def delivery_otp_verified?
    delivery_otp_verified_at.present?
  end

  # The OTP the customer shows the courier; only visible to them while the parcel is out for delivery.
  def delivery_otp_for_customer
    delivery_otp if status == "out_for_delivery" && !delivery_otp_verified?
  end

  def verify_delivery_otp!(code)
    return false if delivery_otp.blank? || code.blank? || delivery_otp_verified?
    return false if delivery_otp_attempts.to_i >= MAX_DELIVERY_OTP_ATTEMPTS

    provided = code.to_s.strip
    stored = delivery_otp.to_s
    unless stored.bytesize == provided.bytesize && ActiveSupport::SecurityUtils.secure_compare(stored, provided)
      increment!(:delivery_otp_attempts)
      return false
    end

    update!(delivery_otp_verified_at: Time.current)
    log_activity!(activity_type: "delivery_otp_verified", description: "Delivery OTP verified", visible_to_customer: true)
    true
  end

  def log_activity!(activity_type:, description:, actor: nil, visible_to_customer: true, metadata: {})
    order_activities.create!(
      activity_type: activity_type.to_s,
      description: description,
      actor: actor,
      visible_to_customer: visible_to_customer,
      metadata: metadata || {}
    )
  rescue => e
    Rails.logger.error("[OrderActivity] failed for #{order_number}: #{e.message}")
    nil
  end

  def update_status!(new_status, notes: nil, created_by: nil)
    new_status = new_status.to_s
    return false unless valid_status_transition?(new_status)

    transaction do
      lock!
      return false unless valid_status_transition?(new_status)

      attrs = { status: new_status }
      attrs[:packed_at] = Time.current if new_status == "packed" && packed_at.nil?
      attrs[:ready_to_ship_at] = Time.current if new_status == "ready_to_ship" && ready_to_ship_at.nil?
      attrs[:shipped_at] = Time.current if new_status == "shipped" && shipped_at.nil?
      attrs[:delivered_at] = Time.current if new_status == "delivered" && delivered_at.nil?
      attrs[:cancelled_at] = Time.current if new_status == "cancelled" && cancelled_at.nil?
      attrs[:rto_initiated_at] = Time.current if new_status == "rto_initiated" && rto_initiated_at.nil?
      attrs[:rto_delivered_at] = Time.current if new_status == "rto_delivered" && rto_delivered_at.nil?

      attrs[:shipment_status] = map_order_to_shipment_status(new_status)
      attrs[:return_status] = map_order_to_return_status(new_status) if map_order_to_return_status(new_status)
      attrs[:refund_status] = map_order_to_refund_status(new_status) if map_order_to_refund_status(new_status)

      if new_status == "cancelled"
        # Only stock that was actually deducted is put back; reservations are simply released.
        restore_inventory_on_cancel!(actor: created_by, reason: notes.presence || "Order cancelled")
        InventoryReservationService.release_for_order!(order: self, status: "released")
        cod_collection&.update!(status: "cancelled") if cod_collection && cod_collection.status == "pending"
      elsif new_status == "confirmed"
        InventoryReservationService.confirm_for_order!(order: self, actor: created_by)
      elsif new_status == "delivered" && cash_on_delivery? && cod_collection.present?
        if cod_collection.status == "pending"
          cod_collection.update!(
            status: "collected",
            collected_amount: total_amount,
            collected_at: Time.current
          )
        end
        attrs[:payment_status] = "paid" if payment_pending?
      end

      update!(attrs)
      order_statuses.create!(
        status: new_status,
        notes: notes,
        created_by: created_by
      )
      log_activity!(
        activity_type: "status_changed",
        description: "Order status changed to #{new_status.humanize}#{notes.present? ? " (#{notes})" : ''}",
        actor: created_by,
        visible_to_customer: true,
        metadata: { status: new_status }
      )
    end

    release_offer_usage! if new_status.in?(%w[cancelled payment_failed])
    announce_delivery_otp! if new_status == "out_for_delivery"
    alert_owner_of_status!(new_status)
    assign_invoice_number! if INVOICE_STATUSES.include?(new_status)
    AutoRefundJob.perform_later(id, "Order cancelled") if new_status == "cancelled" && refund_due_on_cancel?
    NotificationMailer.order_status_updated(account, self, new_status).deliver_later if account&.email.present?
    NotificationService.notify_order_event(self, new_status)
    OrderTrackingChannel.broadcast_order(reload)
    true
  end

  def advance_to_status!(target_status, notes: nil, created_by: nil)
    target_status = target_status.to_s
    return true if status == target_status
    return update_status!(target_status, notes: notes, created_by: created_by) if valid_status_transition?(target_status)

    forward_chain = %w[pending confirmed processing packed ready_to_ship shipped in_transit out_for_delivery delivered]
    current_idx = forward_chain.index(status)
    target_idx = forward_chain.index(target_status)

    if current_idx && target_idx && target_idx > current_idx
      ((current_idx + 1)..target_idx).each do |idx|
        step = forward_chain[idx]
        step_note = (idx == target_idx) ? notes : "Progressed automatically to #{step.humanize}"
        update_status!(step, notes: step_note, created_by: created_by)
      end
      return true
    end

    false
  end

  def add_status_notes(notes, created_by: nil, visible_to_customer: true)
    record = order_statuses.create!(
      status: status,
      notes: notes,
      created_by: created_by || account
    )
    log_activity!(
      activity_type: "note_added",
      description: notes,
      actor: created_by || account,
      visible_to_customer: visible_to_customer
    )
    OrderTrackingChannel.broadcast_order(reload)
    record
  end

  def total_items
    if order_items.loaded?
      order_items.sum(&:active_quantity)
    else
      order_items.sum("GREATEST(quantity - cancelled_quantity, 0)")
    end
  end

  def formatted_order_number
    "##{order_number}"
  end

  def shipping_address_full
    shipping_address&.full_address
  end

  def billing_address_full
    billing_address&.full_address
  end

  def estimated_delivery_date
    estimated_delivery&.strftime("%d %b %Y")
  end

  def push_to_shiprocket!(created_by: nil, courier_id: nil, auto_assign_awb: true)
    ShiprocketFulfillmentService.create_shipment!(
      order: self,
      actor: created_by,
      courier_id: courier_id,
      auto_assign_awb: auto_assign_awb
    )
  end

  private

  def restore_inventory_on_cancel!(actor: nil, reason: "Order cancelled")
    items = order_items.includes(:variant, :product).to_a
    InventoryService.restore_items!(items: items, order: self, actor: actor, movement_type: "cancellation_restoration", reason: reason)
  end

  def assign_order_number
    self.order_number ||= self.class.generate_order_number
  end

  def create_initial_status
    order_statuses.create!(
      status: status || "pending",
      notes: "Order Placed Successfully.",
      created_by: account
    )
    log_activity!(
      activity_type: "order_placed",
      description: "Order ##{order_number} placed via #{payment_method.to_s.humanize}",
      actor: account,
      visible_to_customer: true
    )
  end

  def set_default_estimated_delivery
    self.estimated_delivery ||= 5.days.from_now.in_time_zone("Asia/Kolkata")
  end

  def map_order_to_shipment_status(order_status)
    case order_status
    when "packed" then "packed"
    when "ready_to_ship" then "ready_to_ship"
    when "shipped" then "shipped"
    when "in_transit" then "in_transit"
    when "out_for_delivery" then "out_for_delivery"
    when "delivered" then "delivered"
    when "delivery_failed" then "delivery_failed"
    when "ndr_pending" then "ndr_pending"
    when "rto_initiated" then "rto_initiated"
    when "rto_in_transit" then "rto_in_transit"
    when "rto_delivered" then "rto_delivered"
    when "cancelled" then "cancelled"
    else shipment_status
    end
  end

  def map_order_to_return_status(order_status)
    case order_status
    when "return_requested" then "requested"
    when "return_approved" then "approved"
    when "return_rejected" then "rejected"
    when "returned" then "returned"
    else nil
    end
  end

  def map_order_to_refund_status(order_status)
    case order_status
    when "refund_pending" then "pending"
    when "refund_initiated" then "initiated"
    when "refunded" then "refunded"
    else nil
    end
  end

  def valid_status_transition?(new_status)
    valid_transitions = {
      "pending" => %w[pending_payment confirmed payment_failed cancelled],
      "pending_payment" => %w[confirmed payment_failed cancelled],
      "payment_failed" => %w[pending_payment confirmed cancelled pending],
      "confirmed" => %w[processing packed ready_to_ship cancelled],
      "processing" => %w[packed ready_to_ship shipped cancelled],
      "packed" => %w[ready_to_ship shipped cancelled],
      "ready_to_ship" => %w[shipped cancelled],
      "shipped" => %w[in_transit out_for_delivery delivered delivery_failed ndr_pending rto_initiated],
      "in_transit" => %w[out_for_delivery delivered delivery_failed ndr_pending rto_initiated],
      "out_for_delivery" => %w[delivered delivery_failed ndr_pending rto_initiated],
      "delivery_failed" => %w[out_for_delivery ndr_pending rto_initiated delivered],
      "ndr_pending" => %w[out_for_delivery rto_initiated delivered],
      "rto_initiated" => %w[rto_in_transit rto_delivered returned],
      "rto_in_transit" => %w[rto_delivered returned],
      "rto_delivered" => %w[returned refund_pending refunded],
      "delivered" => %w[return_requested returned refund_pending refund_initiated refunded],
      "return_requested" => %w[return_approved return_rejected returned],
      "return_approved" => %w[returned refund_pending refund_initiated refunded],
      "return_rejected" => %w[delivered],
      "returned" => %w[refund_pending refund_initiated refunded],
      "refund_pending" => %w[refund_initiated refunded],
      "refund_initiated" => %w[refunded],
      "cancelled" => %w[refund_pending refund_initiated refunded],
      "refunded" => []
    }

    valid_transitions[status]&.include?(new_status)
  end
end
