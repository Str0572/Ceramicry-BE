# Lightweight order row for the "My orders" list (no tracking history, refunds or activity).
class OrderListSerializer < ActiveModel::Serializer
  attributes :id, :order_number, :status, :status_display, :payment_status, :payment_method, :total_amount,
             :total_items, :created_at, :estimated_delivery, :delivered_at, :invoice_available,
             :can_be_cancelled, :can_be_returned, :can_retry_payment, :reservation_expires_at, :awb_code, :items

  def status_display
    object.status.humanize
  end

  def total_items
    object.total_items
  end

  def invoice_available
    object.invoice_available?
  end

  def can_be_cancelled
    object.can_be_cancelled?
  end

  def can_be_returned
    object.can_be_returned?
  end

  def can_retry_payment
    object.online_payment? && object.status.in?(%w[pending pending_payment payment_failed]) &&
      object.payment_status.in?(%w[payment_pending failed])
  end

  def reservation_expires_at
    object.reservation_expires_at if object.status.in?(%w[pending pending_payment])
  end

  def awb_code
    object.shiprocket_shipment&.awb_code
  end

  def items
    object.order_items.map do |oi|
      img = oi.variant&.product_images&.first
      {
        id: oi.id,
        product_name: oi.product_name,
        product_slug: oi.product&.slug,
        variant_details: oi.variant_details,
        quantity: oi.active_quantity,
        image: img ? ImageUrl.for(img, width: 200) : nil
      }
    end
  end
end
