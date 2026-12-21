# Operational alerts for the store owner (payments, stock, refunds, backups).
# Sends an email to ALERT_EMAIL (falls back to the support email in Business Settings)
# and, when SLACK_WEBHOOK_URL is set, a Slack message. Identical alerts are sent at most
# once every 15 minutes so a retrying webhook cannot flood the inbox.
class AlertService
  DEDUPE_WINDOW = 15.minutes

  def self.notify(title:, message:, severity: "warning", context: {})
    dedupe_key = "alerts/#{Digest::SHA256.hexdigest("#{title}|#{message}")[0, 24]}"
    return false unless Rails.cache.write(dedupe_key, true, expires_in: DEDUPE_WINDOW, unless_exist: true)

    Rails.logger.warn("[ALERT][#{severity}] #{title} - #{message} #{context.to_json}")
    AlertDeliveryJob.perform_later(title, message, severity, context.as_json)
    true
  rescue StandardError => e
    Rails.logger.error("[AlertService] could not queue alert: #{e.message}")
    false
  end

  def self.deliver!(title, message, severity, context)
    subject = "Store Alert (#{severity.humanize}) - #{title}"
    body = [ message, context.presence && "Details: #{context.to_json}" ].compact.join("\n\n")

    recipient = ENV["ALERT_EMAIL"].presence || BusinessSetting.current.support_email
    NotificationMailer.generic_notification(recipient, subject, body).deliver_now if recipient.present?

    webhook = ENV["SLACK_WEBHOOK_URL"].presence
    HTTParty.post(webhook, body: { text: "*#{subject}*\n#{body}" }.to_json, headers: { "Content-Type" => "application/json" }, timeout: 10) if webhook
  end
end
