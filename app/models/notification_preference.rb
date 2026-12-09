class NotificationPreference < ApplicationRecord
  belongs_to :account

  def self.for_account(account)
    find_or_create_by!(account_id: account.id)
  end

  def allows_event?(event_type, promotional: false)
    return promotional_opt_in? if promotional

    evt = event_type.to_s
    return order_updates? if evt.start_with?("order_")
    return payment_updates? if evt.start_with?("payment_", "refund_")
    return delivery_updates? if evt.start_with?("delivery_", "shipment_")
    return support_updates? if evt.start_with?("support_")

    true
  end
end
