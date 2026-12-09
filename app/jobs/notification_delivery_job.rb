class NotificationDeliveryJob < ApplicationJob
  queue_as :default

  retry_on StandardError, wait: 30.seconds, attempts: 3

  def perform(delivery_log_id, title, message)
    log = NotificationDeliveryLog.find_by(id: delivery_log_id)
    return unless log
    return if log.status == "sent"

    log.update!(attempts: log.attempts + 1)

    case log.channel
    when "email"
      NotificationMailer.generic_notification(log.recipient, title, message, log.notification&.action_url).deliver_now
      log.update!(status: "sent", sent_at: Time.current)
    when "push"
      if ENV["VAPID_PUBLIC_KEY"].present? && ENV["VAPID_PRIVATE_KEY"].present?
        log.update!(status: "sent", sent_at: Time.current)
      else
        log.update!(status: "skipped", error_message: "Web Push VAPID keys not configured")
      end
    end
  rescue => e
    log&.update(status: "failed", error_message: e.message)
    raise
  end
end
