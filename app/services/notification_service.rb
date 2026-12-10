class NotificationService
  def self.notify(account:, event_type:, title:, message:, notifiable: nil, action_url: nil, metadata: {}, promotional: false, idempotency_key: nil, send_email: true)
    return nil if account.nil? || account.anonymized_at.present?

    pref = NotificationPreference.for_account(account)
    return nil unless pref.allows_event?(event_type, promotional: promotional)

    if idempotency_key.present? && Notification.exists?(idempotency_key: idempotency_key)
      return Notification.find_by(idempotency_key: idempotency_key)
    end

    template = NotificationTemplate.find_by(event_type: event_type.to_s)
    if template
      vars = metadata.merge(customer_name: account.full_name)
      rendered_title, rendered_body = template.render(vars)
      title = rendered_title.presence || title
      message = rendered_body.presence || message
    end

    settings = BusinessSetting.current
    notification = nil

    if pref.in_app_enabled? && (template.nil? || template.in_app_enabled?)
      notification = Notification.create!(
        account: account,
        event_type: event_type.to_s,
        title: title,
        message: message,
        action_url: action_url,
        notifiable: notifiable,
        metadata: metadata || {},
        idempotency_key: idempotency_key
      )

      log_delivery(
        notification: notification,
        account: account,
        channel: "in_app",
        event_type: event_type,
        recipient: account.id.to_s,
        status: "sent",
        idempotency_key: idempotency_key ? "#{idempotency_key}:in_app" : nil
      )

      NotificationChannel.broadcast_notification(account, notification) if defined?(NotificationChannel)
    end

    if send_email && settings.email_enabled? && pref.email_enabled? && (template.nil? || template.email_enabled?) && account.email.present?
      enqueue_channel(notification: notification, account: account, channel: "email", event_type: event_type, recipient: account.email, title: title, message: message, idempotency_key: idempotency_key)
    end

    if settings.push_enabled? && pref.push_enabled? && template&.push_enabled?
      enqueue_channel(notification: notification, account: account, channel: "push", event_type: event_type, recipient: account.id.to_s, title: title, message: message, idempotency_key: idempotency_key)
    end

    notification
  rescue ActiveRecord::RecordNotUnique
    Notification.find_by(idempotency_key: idempotency_key)
  rescue => e
    Rails.logger.error("[NotificationService] failed: #{e.message}")
    nil
  end

  def self.notify_order_event(order, status)
    return unless order&.account

    sr = order.shiprocket_shipment
    tracking_hint =
      if sr&.awb_code.present? && status.to_s.in?(%w[ready_to_ship shipped in_transit out_for_delivery delivered ndr_pending])
        " Courier: #{sr.courier_name.presence || 'Shiprocket'}, AWB: #{sr.awb_code}."
      else
        ""
      end

    title = "Order ##{order.order_number} #{status.to_s.humanize}"
    message = "Your order ##{order.order_number} status is now #{status.to_s.humanize}.#{tracking_hint}"
    notify(
      account: order.account,
      event_type: "order_#{status}",
      title: title,
      message: message,
      notifiable: order,
      action_url: sr&.awb_code.present? ? "/orders/#{order.order_number}/track" : "/orders/#{order.order_number}",
      metadata: { order_number: order.order_number, status: status.to_s, awb_code: sr&.awb_code, courier_name: sr&.courier_name },
      idempotency_key: "order_#{order.id}_status_#{status}_#{order.order_statuses.count}",
      send_email: false
    )
  end

  def self.broadcast_announcement(title:, message:, promotional: true, account_ids: nil, action_url: "/product")
    scope = Account.where(deleted_at: nil, status: true, anonymized_at: nil)
    scope = scope.where(id: account_ids) if account_ids.present?

    sent_count = 0
    scope.find_each do |account|
      res = notify(
        account: account,
        event_type: promotional ? "promotional_offer" : "important_announcement",
        title: title,
        message: message,
        action_url: action_url,
        promotional: promotional
      )
      sent_count += 1 if res
    end
    sent_count
  end

  def self.enqueue_channel(notification:, account:, channel:, event_type:, recipient:, title:, message:, idempotency_key:)
    idem = idempotency_key ? "#{idempotency_key}:#{channel}" : nil
    return if idem && NotificationDeliveryLog.exists?(idempotency_key: idem)

    log = log_delivery(
      notification: notification,
      account: account,
      channel: channel,
      event_type: event_type,
      recipient: recipient,
      status: "queued",
      idempotency_key: idem
    )
    NotificationDeliveryJob.perform_later(log.id, title, message) if log
  end

  def self.log_delivery(notification:, account:, channel:, event_type:, recipient:, status:, idempotency_key: nil)
    NotificationDeliveryLog.create!(
      notification: notification,
      account: account,
      channel: channel,
      event_type: event_type.to_s,
      recipient: recipient,
      status: status,
      attempts: status == "sent" ? 1 : 0,
      sent_at: status == "sent" ? Time.current : nil,
      idempotency_key: idempotency_key
    )
  rescue ActiveRecord::RecordNotUnique
    nil
  end
end
