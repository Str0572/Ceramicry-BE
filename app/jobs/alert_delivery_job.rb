class AlertDeliveryJob < ApplicationJob
  queue_as :default
  retry_on StandardError, wait: 30.seconds, attempts: 3

  def perform(title, message, severity, context)
    AlertService.deliver!(title, message, severity, context || {})
  end
end
