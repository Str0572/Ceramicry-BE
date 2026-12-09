class InventoryService
  class InsufficientStockError < StandardError; end

  def self.adjust_stock!(variant:, delta:, movement_type:, reason:, actor: nil, order: nil, metadata: {})
    raise ArgumentError, "Reason is required for stock changes" if reason.blank?

    delta = delta.to_i
    movement = nil

    ActiveRecord::Base.transaction do
      locked = Variant.lock.find(variant.id)
      prev_stock = locked.stock_quantity.to_i
      new_stock = prev_stock + delta

      if new_stock < 0
        raise InsufficientStockError, "Cannot reduce stock below 0 for #{locked.sku}"
      end
      if new_stock < locked.reserved_quantity.to_i
        raise InsufficientStockError, "Cannot reduce physical stock (#{new_stock}) below reserved stock (#{locked.reserved_quantity}) for #{locked.sku}"
      end

      locked.update!(stock_quantity: new_stock)

      movement = StockMovement.create!(
        variant: locked,
        product: locked.product,
        order: order,
        actor: actor,
        movement_type: movement_type.to_s,
        quantity_change: delta,
        previous_stock: prev_stock,
        new_stock: new_stock,
        reason: reason.to_s,
        metadata: metadata || {}
      )

      if delta.abs >= 50
        InventoryAlert.create!(
          variant: locked,
          alert_type: "unusual_change",
          status: "open",
          stock_at_alert: new_stock,
          message: "Large stock change (#{delta >= 0 ? "+#{delta}" : delta}) on #{locked.sku}: #{reason}"
        )
      end

      AuditLog.record!(
        action: "stock_#{movement_type}",
        resource: locked,
        actor: actor,
        before_data: { stock_quantity: prev_stock },
        after_data: { stock_quantity: new_stock, reason: reason }
      )
    end

    movement
  end

  def self.deduct_for_order!(order:, items:, actor: nil)
    ActiveRecord::Base.transaction do
      variant_ids = items.filter_map(&:variant_id).uniq.sort
      locked_variants = Variant.lock.where(id: variant_ids).index_by(&:id)

      items.each do |item|
        variant = locked_variants[item.variant_id]
        next unless variant

        qty = item.respond_to?(:qty) ? item.qty.to_i : item.quantity.to_i
        next if StockMovement.exists?(order_id: order.id, variant_id: variant.id, movement_type: "order_deduction")

        if variant.available_quantity < qty
          raise InsufficientStockError, "Insufficient stock for #{variant.sku}. Available: #{variant.available_quantity}"
        end

        prev_stock = variant.stock_quantity
        new_stock = prev_stock - qty
        variant.update!(stock_quantity: new_stock)

        StockMovement.create!(
          variant: variant,
          product: variant.product,
          order: order,
          actor: actor,
          movement_type: "order_deduction",
          quantity_change: -qty,
          previous_stock: prev_stock,
          new_stock: new_stock,
          reason: "Order ##{order.order_number} placed"
        )
      end
    end
  end

  def self.restore_items!(items:, order:, actor: nil, movement_type: "cancellation_restoration", reason: "Order cancelled")
    ActiveRecord::Base.transaction do
      variant_ids = items.filter_map(&:variant_id).uniq.sort
      return if variant_ids.empty?

      locked_variants = Variant.lock.where(id: variant_ids).index_by(&:id)
      items.each do |item|
        variant = locked_variants[item.variant_id]
        next unless variant

        qty = item.respond_to?(:active_quantity) ? item.active_quantity : item.quantity.to_i
        next if qty <= 0

        already_restored = StockMovement.where(order_id: order.id, variant_id: variant.id, movement_type: movement_type).sum(:quantity_change)
        next if already_restored >= qty

        restore_qty = qty - already_restored
        prev_stock = variant.stock_quantity
        new_stock = prev_stock + restore_qty
        variant.update!(stock_quantity: new_stock)

        StockMovement.create!(
          variant: variant,
          product: variant.product,
          order: order,
          actor: actor,
          movement_type: movement_type,
          quantity_change: restore_qty,
          previous_stock: prev_stock,
          new_stock: new_stock,
          reason: reason
        )
      end
    end
  end
end
