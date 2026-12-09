class NotificationChannel < ApplicationCable::Channel
  def subscribed
    return reject unless current_actor.is_a?(Account)

    stream_for current_actor
  end

  def self.broadcast_notification(account, notification)
    return unless account && notification

    broadcast_to(account, {
      id: notification.id,
      event_type: notification.event_type,
      title: notification.title,
      message: notification.message,
      action_url: notification.action_url,
      read_at: notification.read_at,
      created_at: notification.created_at,
      unread_count: account.notifications.unread.count
    })
  end
end
