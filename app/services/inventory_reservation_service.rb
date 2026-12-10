class InventoryReservationService
  class InsufficientStockError < StandardError; end

  DEFAULT_TTL = 15.minutes

  def self.reserve_for_order!(account:, order:, items:, ttl: DEFAULT_TTL)
    ActiveRecord::Base.transaction do
      variant_ids = items.filter_map(&:variant_id).uniq.sort
      locked_variants = Variant.lock.where(id: variant_ids).index_by(&:id)
      expires_at = Time.current + ttl

      items.each do |item|
        variant = locked_variants[item.variant_id]
        qty = item.respond_to?(:qty) ? item.qty.to_i : item.quantity.to_i
        if variant.nil? || variant.deleted? || item.product&.deleted? || !item.product&.active?
          raise InsufficientStockError, "#{item.product&.name || 'Item'} is no longer available"
        end
        if variant.available_quantity < qty
          raise InsufficientStockError, "Insufficient stock for #{item.product.name} (#{variant.sku}). Available: #{variant.available_quantity}"
        end

        variant.update!(reserved_quantity: variant.reserved_quantity + qty)
        InventoryReservation.create!(
          variant: variant,
          account: account,
          order: order,
          quantity: qty,
          status: "active",
          expires_at: expires_at
        )
      end
    end
  end

  def self.confirm_for_order!(order:, actor: nil)
    ActiveRecord::Base.transaction do
      reservations = InventoryReservation.where(order_id: order.id, status: "active").order(:variant_id).to_a
      if reservations.empty?
        # The hold expired (late payment) or never existed: take the stock now, if it is still there.
        deduct_without_reservation!(order: order, actor: actor)
        return
      end

      variant_ids = reservations.map(&:variant_id).uniq.sort
      locked_variants = Variant.lock.where(id: variant_ids).index_by(&:id)

      reservations.each do |res|
        variant = locked_variants[res.variant_id]
        next unless variant

        qty = res.quantity
        prev_stock = variant.stock_quantity
        new_reserved = [ variant.reserved_quantity - qty, 0 ].max
        new_stock = [ prev_stock - qty, new_reserved ].max

        variant.update!(reserved_quantity: new_reserved, stock_quantity: new_stock)
        res.update!(status: "confirmed", confirmed_at: Time.current)

        unless StockMovement.exists?(order_id: order.id, variant_id: variant.id, movement_type: "order_deduction")
          StockMovement.create!(
            variant: variant,
            product: variant.product,
            order: order,
            actor: actor,
            movement_type: "order_deduction",
            quantity_change: -(prev_stock - new_stock),
            previous_stock: prev_stock,
            new_stock: new_stock,
            reason: "Confirmed reservation for Order ##{order.order_number}"
          )
        end
      end
    end
  end

  def self.deduct_without_reservation!(order:, actor: nil)
    return if StockMovement.exists?(order_id: order.id, movement_type: "order_deduction")

    items = order.order_items.includes(:variant, :product).to_a
    InventoryService.deduct_for_order!(order: order, items: items, actor: actor)
  rescue InventoryService::InsufficientStockError => e
    raise InsufficientStockError, e.message
  end

  def self.release_for_order!(order:, status: "released")
    ActiveRecord::Base.transaction do
      reservations = InventoryReservation.where(order_id: order.id, status: "active").order(:variant_id).to_a
      return 0 if reservations.empty?

      variant_ids = reservations.map(&:variant_id).uniq.sort
      locked_variants = Variant.lock.where(id: variant_ids).index_by(&:id)

      reservations.each do |res|
        variant = locked_variants[res.variant_id]
        if variant
          variant.update!(reserved_quantity: [ variant.reserved_quantity - res.quantity, 0 ].max)
        end
        res.update!(status: status, released_at: Time.current)
      end
      reservations.size
    end
  end

  def self.release_expired!
    released_count = 0
    expired_order_ids = InventoryReservation.expired_active.distinct.pluck(:order_id)

    expired_order_ids.each do |oid|
      if oid
        order = Order.find_by(id: oid)
        if order && order.status.in?(%w[pending pending_payment payment_failed]) && !order.paid?
          released_count += release_for_order!(order: order, status: "expired")
          order.update_status!("payment_failed", notes: "Payment not completed within the stock hold window.", created_by: nil) if order.status == "pending_payment"
        elsif order
          # Order already confirmed/paid, clean up stale reservation record
          released_count += release_for_order!(order: order, status: "released")
        end
      end
    end

    # Clean up any unattached expired reservations
    InventoryReservation.expired_active.where(order_id: nil).find_each do |res|
      ActiveRecord::Base.transaction do
        variant = Variant.lock.find_by(id: res.variant_id)
        variant&.update!(reserved_quantity: [ variant.reserved_quantity - res.quantity, 0 ].max)
        res.update!(status: "expired", released_at: Time.current)
        released_count += 1
      end
    end

    released_count
  end
end
