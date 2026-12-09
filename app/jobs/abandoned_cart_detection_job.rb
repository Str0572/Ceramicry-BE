class AbandonedCartDetectionJob < ApplicationJob
  queue_as :default

  def perform
    hours = BusinessSetting.current.abandoned_cart_hours
    cutoff = hours.hours.ago

    Cart.joins(:cart_items, :account)
        .where(accounts: { status: true, deleted_at: nil, anonymized_at: nil })
        .where("carts.updated_at <= ?", cutoff)
        .distinct
        .find_each do |cart|
      next if AbandonedCartEvent.where(cart_id: cart.id, status: %w[detected reminded])
                                .where("created_at >= ?", 24.hours.ago).exists?

      items = cart.cart_items.includes(:variant).to_a
      next if items.empty?

      total = items.sum { |i| (i.variant&.price || 0).to_d * i.qty }
      event = AbandonedCartEvent.create!(
        cart: cart,
        account: cart.account,
        cart_total: total,
        items_count: items.sum(&:qty),
        status: "detected"
      )

      pref = NotificationPreference.for_account(cart.account)
      next unless pref.promotional_opt_in?

      NotificationService.notify(
        account: cart.account,
        event_type: "abandoned_cart_reminder",
        title: "You left handcrafted ceramics in your cart",
        message: "Complete your order of ₹#{total.round(0)} before items sell out.",
        action_url: "/cart?recovery_token=#{event.recovery_token}",
        promotional: true,
        idempotency_key: "abandoned_cart_#{event.id}"
      )
      event.update!(status: "reminded", reminded_at: Time.current, reminder_channel: "in_app_email")
    end
  end
end
