class OrderSerializer < ActiveModel::Serializer
  include Rails.application.routes.url_helpers

  attributes :id, :order_number, :formatted_order_number, :invoice_number, :invoice_issued_at,
             :status, :status_display, :shipment_status, :return_status, :refund_status,
             :payment_status, :payment_status_display, :payment_method, :subtotal,
             :tax_amount, :cgst_amount, :sgst_amount, :igst_amount, :gst_type, :place_of_supply,
             :shipping_amount, :discount_amount, :automatic_discount_amount, :total_amount, :total_items,
             :notes, :shipped_at, :delivered_at, :cancelled_at, :estimated_delivery,
             :ndr_status, :ndr_reason, :ndr_attempts, :rto_status, :rto_initiated_at, :rto_delivered_at,
             :can_be_cancelled, :can_be_returned, :proof_of_delivery_url, :shiprocket,
             :tracking_events, :shipments, :activities, :refunds, :credit_notes, :return_requests,
             :created_at, :updated_at

  belongs_to :account, serializer: AccountSerializer
  belongs_to :shipping_address, serializer: AddressSerializer
  belongs_to :billing_address, serializer: AddressSerializer
  has_many :order_items, serializer: OrderItemSerializer
  has_many :order_statuses, serializer: OrderStatusSerializer

  def formatted_order_number
    "##{object.order_number}"
  end

  def status_display
    object.status.humanize
  end

  def payment_status_display
    case object.payment_status
    when "payment_pending", "pending"
      "Pending"
    when "paid"
      "Paid"
    when "failed"
      "Failed"
    when "payment_refunded", "refunded"
      "Refunded"
    when "partially_refunded"
      "Partially Refunded"
    else
      object.payment_status.to_s.humanize
    end
  end

  def can_be_cancelled
    object.can_be_cancelled?
  end

  def can_be_returned
    object.can_be_returned?
  end

  def proof_of_delivery_url
    return nil unless object.proof_of_delivery.attached?

    Rails.application.routes.url_helpers.rails_blob_url(object.proof_of_delivery, only_path: false)
  end

  def shiprocket
    sr = object.shiprocket_shipment
    return nil unless sr

    {
      sr_order_id: sr.sr_order_id,
      sr_shipment_id: sr.sr_shipment_id,
      awb_code: sr.awb_code,
      courier_name: sr.courier_name,
      status: sr.status,
      tracking_url: sr.tracking_url,
      last_status: sr.last_shiprocket_status,
      last_synced_at: sr.last_synced_at,
      pickup_status: sr.pickup_status,
      pickup_scheduled_date: sr.pickup_scheduled_date,
      estimated_delivery_date: sr.estimated_delivery_date
    }
  end

  def tracking_events
    object.shipment_tracking_events.recent.limit(50).map do |ev|
      {
        id: ev.id,
        status: ev.sr_status,
        normalized_status: ev.normalized_status,
        description: ev.description,
        location: ev.location,
        event_time: ev.event_time
      }
    end
  end

  def shipments
    object.shipments.map do |s|
      {
        id: s.id,
        shipment_number: s.shipment_number,
        carrier: s.carrier,
        courier_name: s.courier_name,
        awb_code: s.awb_code,
        tracking_url: s.tracking_url,
        status: s.status,
        shipped_at: s.shipped_at,
        delivered_at: s.delivered_at
      }
    end
  end

  def activities
    object.order_activities.customer_visible.recent.limit(30).map do |a|
      {
        id: a.id,
        activity_type: a.activity_type,
        description: a.description,
        actor: a.actor_name,
        created_at: a.created_at
      }
    end
  end

  def refunds
    object.refunds.recent.map do |r|
      {
        id: r.id,
        refund_number: r.refund_number,
        amount: r.amount.to_f,
        reason: r.reason,
        status: r.status,
        processed_at: r.processed_at,
        created_at: r.created_at
      }
    end
  end

  def credit_notes
    object.credit_notes.recent.map do |cn|
      {
        id: cn.id,
        credit_note_number: cn.credit_note_number,
        total_amount: cn.total_amount.to_f,
        reason: cn.reason,
        issued_at: cn.issued_at
      }
    end
  end

  def return_requests
    object.return_requests.recent.map do |rr|
      {
        id: rr.id,
        return_number: rr.return_number,
        status: rr.status,
        reason: rr.reason,
        refund_amount: rr.refund_amount.to_f,
        created_at: rr.created_at
      }
    end
  end
end
