class OrderModificationService
  class ModificationError < StandardError; end

  def self.cancel_items!(order:, item_cancellations:, actor: nil, reason: "Partial cancellation")
    raise ModificationError, "Order cannot be modified at stage #{order.status}" unless order.can_be_cancelled?

    cancelled_value = 0.to_d

    ActiveRecord::Base.transaction do
      order.lock!

      item_cancellations.each do |entry|
        oi = order.order_items.find(entry[:order_item_id])
        qty = entry[:quantity].to_i
        next if qty <= 0
        if qty > oi.active_quantity
          raise ModificationError, "Cannot cancel #{qty} of #{oi.product_name}; only #{oi.active_quantity} active."
        end

        oi.cancelled_quantity += qty
        oi.status = oi.active_quantity.zero? ? "cancelled" : "partially_cancelled"
        oi.save!

        # Restore stock proportionally
        if oi.variant && StockMovement.exists?(order_id: order.id, variant_id: oi.variant_id, movement_type: "order_deduction")
          InventoryService.adjust_stock!(
            variant: oi.variant,
            delta: qty,
            movement_type: "cancellation_restoration",
            reason: "Partial cancellation on Order ##{order.order_number}: #{reason}",
            actor: actor,
            order: order
          )
        end

        cancelled_value += (oi.paid_amount.to_d / oi.quantity.to_d * qty).round(2)
      end

      if order.order_items.reload.all? { |i| i.active_quantity.zero? }
        order.update_status!("cancelled", notes: reason, created_by: actor)
        return order
      end

      recalculate_order_totals!(order)
      order.log_activity!(
        activity_type: "partial_cancellation",
        description: "Cancelled item(s) worth ₹#{cancelled_value.round(2)}: #{reason}",
        actor: actor,
        visible_to_customer: true
      )
    end

    # Refund the difference after the cancellation is committed (gateway call outside the transaction).
    order.reload
    if order.online_payment? && %w[paid partially_refunded].include?(order.payment_status) && !order.cancelled?
      refundable_diff = [ RefundService.refundable_balance(order) - order.total_amount.to_d, 0.to_d ].max
      if refundable_diff > 0.01.to_d
        RefundService.issue_refund!(
          order: order,
          amount: refundable_diff,
          reason: "Partial cancellation: #{reason}",
          admin: actor.is_a?(AdminUser) ? actor : nil
        )
      end
    end

    NotificationService.notify(
      account: order.account,
      event_type: "order_partial_cancelled",
      title: "Items Cancelled in Order ##{order.order_number}",
      message: "Cancelled item(s) worth ₹#{cancelled_value.round(2)}. Updated order total is ₹#{order.reload.total_amount}.",
      notifiable: order,
      action_url: "/orders/#{order.order_number}",
      idempotency_key: "partial_cancel_#{order.id}_#{order.order_activities.count}"
    )

    OrderTrackingChannel.broadcast_order(order.reload)
    order
  end

  def self.update_item_quantity!(order:, order_item_id:, new_quantity:, actor: nil, reason: "Pre-dispatch edit")
    raise ModificationError, "Order cannot be edited after dispatch" unless order.can_be_edited_before_dispatch?

    new_qty = new_quantity.to_i
    raise ModificationError, "Quantity must be positive" if new_qty <= 0

    ActiveRecord::Base.transaction do
      order.lock!
      oi = order.order_items.find(order_item_id)
      delta = new_qty - oi.quantity
      return order if delta.zero?

      if delta.positive?
        if oi.variant.nil? || oi.variant.available_quantity < delta
          raise ModificationError, "Insufficient stock to increase quantity by #{delta}"
        end
        if StockMovement.exists?(order_id: order.id, variant_id: oi.variant_id, movement_type: "order_deduction")
          InventoryService.adjust_stock!(variant: oi.variant, delta: -delta, movement_type: "order_deduction", reason: "Pre-dispatch quantity increase (#{order.order_number})", actor: actor, order: order)
        end
      elsif StockMovement.exists?(order_id: order.id, variant_id: oi.variant_id, movement_type: "order_deduction")
        InventoryService.adjust_stock!(variant: oi.variant, delta: delta.abs, movement_type: "cancellation_restoration", reason: "Pre-dispatch quantity decrease (#{order.order_number})", actor: actor, order: order)
      end

      scale = new_qty.to_d / oi.quantity.to_d
      oi.update!(
        quantity: new_qty,
        discount_amount: (oi.discount_amount.to_d * scale).round(2),
        taxable_value: (oi.taxable_value.to_d * scale).round(2),
        tax_amount: (oi.tax_amount.to_d * scale).round(2),
        cgst_amount: (oi.cgst_amount.to_d * scale).round(2),
        sgst_amount: (oi.sgst_amount.to_d * scale).round(2),
        igst_amount: (oi.igst_amount.to_d * scale).round(2),
        paid_amount: (oi.paid_amount.to_d * scale).round(2)
      )
      recalculate_order_totals!(order)
      order.log_activity!(
        activity_type: "order_edited",
        description: "Updated #{oi.product_name} quantity to #{new_qty}: #{reason}",
        actor: actor,
        visible_to_customer: true
      )
    end

    NotificationService.notify(
      account: order.account,
      event_type: "order_modified",
      title: "Order ##{order.order_number} Updated",
      message: "An item quantity was updated to #{new_qty}. New order total: ₹#{order.reload.total_amount}.",
      notifiable: order,
      action_url: "/orders/#{order.order_number}",
      idempotency_key: "order_modified_#{order.id}_#{order.order_activities.count}"
    )

    OrderTrackingChannel.broadcast_order(order.reload)
    order
  end

  # Order-item money columns always describe the full ordered quantity; cancelled units are
  # removed proportionally, so the discount and GST already agreed for each line never change.
  # The delivery charge is not re-priced after a partial cancellation.
  def self.recalculate_order_totals!(order)
    items = order.order_items.reload.to_a
    ratio = ->(oi) { oi.quantity.to_i.positive? ? oi.active_quantity.to_d / oi.quantity.to_d : 0.to_d }
    scaled = ->(attr) { items.sum(0.to_d) { |oi| oi.public_send(attr).to_d * ratio.call(oi) }.round(2) }

    original_discount = items.sum(0.to_d) { |oi| oi.discount_amount.to_d }
    discount_factor = original_discount.positive? ? scaled.call(:discount_amount) / original_discount : 0.to_d

    order.update!(
      subtotal: items.sum(0.to_d) { |oi| oi.unit_price.to_d * oi.active_quantity }.round(2),
      discount_amount: (order.discount_amount.to_d * discount_factor).round(2),
      automatic_discount_amount: (order.automatic_discount_amount.to_d * discount_factor).round(2),
      taxable_amount: (scaled.call(:taxable_value) + order.shipping_taxable_value.to_d).round(2),
      tax_amount: (scaled.call(:tax_amount) + order.shipping_tax_amount.to_d).round(2),
      cgst_amount: (scaled.call(:cgst_amount) + (order.gst_type == "cgst_sgst" ? (order.shipping_tax_amount.to_d / 2).round(2) : 0)).round(2),
      sgst_amount: (scaled.call(:sgst_amount) + (order.gst_type == "cgst_sgst" ? (order.shipping_tax_amount.to_d - (order.shipping_tax_amount.to_d / 2).round(2)) : 0)).round(2),
      igst_amount: (scaled.call(:igst_amount) + (order.gst_type == "cgst_sgst" ? 0 : order.shipping_tax_amount.to_d)).round(2),
      total_amount: (scaled.call(:paid_amount) + order.shipping_amount.to_d).round(2)
    )
  end
end
