class OrderModificationService
  class ModificationError < StandardError; end

  def self.cancel_items!(order:, item_cancellations:, actor: nil, reason: "Partial cancellation")
    raise ModificationError, "Order cannot be modified at stage #{order.status}" unless order.can_be_cancelled?

    ActiveRecord::Base.transaction do
      order.lock!
      cancelled_value = 0.to_d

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

        cancelled_value += oi.unit_price.to_d * qty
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

      if order.paid? && cancelled_value > 0
        # Eligible partial refund amount is difference between paid total and new total
        paid_total = order.payment_transactions.successful.sum(:amount).to_d
        already_refunded = order.refunds.where(status: %w[initiated completed]).sum(:amount).to_d
        refundable_diff = [paid_total - already_refunded - order.total_amount.to_d, 0.to_d].max
        if refundable_diff > 0.01.to_d
          RefundService.issue_refund!(
            order: order,
            amount: refundable_diff,
            reason: "Partial cancellation: #{reason}",
            admin: actor.is_a?(AdminUser) ? actor : nil
          )
        end
      end
    end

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

      oi.update!(quantity: new_qty)
      recalculate_order_totals!(order)
      order.log_activity!(
        activity_type: "order_edited",
        description: "Updated #{oi.product_name} quantity to #{new_qty}: #{reason}",
        actor: actor,
        visible_to_customer: true
      )
    end

    OrderTrackingChannel.broadcast_order(order.reload)
    order
  end

  def self.recalculate_order_totals!(order)
    active_items = order.order_items.reload.select { |i| i.active_quantity.positive? }
    sub = active_items.sum(&:total_price).round(2)
    gst = GstCalculator.calculate_for_items(
      items: active_items,
      shipping_state: order.shipping_address&.state,
      seller_state: order.seller_state
    )

    active_items.each do |oi|
      bd = gst[:items][oi.id]
      next unless bd
      oi.update!(
        cgst_amount: bd[:cgst_amount],
        sgst_amount: bd[:sgst_amount],
        igst_amount: bd[:igst_amount],
        tax_amount: bd[:tax_amount]
      )
    end

    settings = BusinessSetting.current
    shipping = sub > settings.free_shipping_threshold.to_d ? 0.to_d : settings.default_shipping_fee.to_d
    discount = [order.discount_amount.to_d, sub].min

    order.update!(
      subtotal: sub,
      tax_amount: gst[:tax_amount],
      cgst_amount: gst[:cgst_amount],
      sgst_amount: gst[:sgst_amount],
      igst_amount: gst[:igst_amount],
      shipping_amount: shipping,
      discount_amount: discount,
      total_amount: [sub + gst[:tax_amount] + shipping - discount - order.automatic_discount_amount.to_d, 0.to_d].max
    )
  end
end
