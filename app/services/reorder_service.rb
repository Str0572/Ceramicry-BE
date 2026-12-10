class ReorderService
  def self.reorder(account:, order:, order_item_ids: nil)
    cart = account.cart || account.create_cart!
    items = order.order_items.includes(product: :subcategory, variant: { product_images_attachments: :blob })
    if order_item_ids.present?
      ids = Array(order_item_ids).map(&:to_i)
      items = items.where(id: ids)
    end

    added_items = []
    price_changes = []
    unavailable_items = []

    ActiveRecord::Base.transaction do
      items.each do |oi|
        product = oi.product
        variant = oi.variant

        if product.nil? || product.deleted? || !product.active?
          unavailable_items << {
            order_item_id: oi.id,
            product_name: oi.product_name,
            variant_details: oi.variant_details,
            reason: "Product is no longer available"
          }
          next
        end

        if variant.nil? || variant.deleted?
          unavailable_items << {
            order_item_id: oi.id,
            product_name: product.name,
            variant_details: oi.variant_details,
            reason: "Variant has been discontinued"
          }
          next
        end

        avail = variant.available_quantity
        if avail <= 0
          unavailable_items << {
            order_item_id: oi.id,
            product_name: product.name,
            variant_details: oi.variant_details,
            reason: "Currently out of stock"
          }
          next
        end

        desired_qty = oi.quantity
        existing_cart_item = cart.cart_items.find_by(product_id: product.id, variant_id: variant.id)
        existing_qty = existing_cart_item&.qty.to_i
        max_addable = [ avail - existing_qty, 0 ].max

        if max_addable <= 0
          unavailable_items << {
            order_item_id: oi.id,
            product_name: product.name,
            variant_details: oi.variant_details,
            reason: "Maximum available stock (#{avail}) already in your cart"
          }
          next
        end

        qty_to_add = [ desired_qty, max_addable ].min
        new_qty = existing_qty + qty_to_add
        current_price = variant.price.to_d

        if existing_cart_item
          existing_cart_item.update!(qty: new_qty, total_price: new_qty * current_price)
        else
          cart.cart_items.create!(
            product: product,
            variant: variant,
            qty: new_qty,
            total_price: new_qty * current_price
          )
        end

        if (current_price - oi.unit_price.to_d).abs > 0.01.to_d || (product.tax_rate.to_d - oi.tax_rate.to_d).abs > 0.01.to_d
          price_changes << {
            product_name: product.name,
            variant_details: oi.variant_details,
            previous_unit_price: oi.unit_price.to_f,
            current_unit_price: current_price.to_f,
            previous_tax_rate: oi.tax_rate.to_f,
            current_tax_rate: product.tax_rate.to_f
          }
        end

        partial_note = qty_to_add < desired_qty ? "Only #{qty_to_add} of #{desired_qty} added due to current stock (#{avail} available)" : nil
        added_items << {
          product_id: product.id,
          product_slug: product.slug,
          product_name: product.name,
          variant_id: variant.id,
          variant_details: oi.variant_details,
          added_quantity: qty_to_add,
          requested_quantity: desired_qty,
          current_unit_price: current_price.to_f,
          note: partial_note
        }
      end
    end

    {
      added_items: added_items,
      price_changes: price_changes,
      unavailable_items: unavailable_items
    }
  end
end
