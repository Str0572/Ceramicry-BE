require_relative "../../app/services/brevo_api_delivery"

ActiveSupport.on_load(:action_mailer) do
  add_delivery_method :brevo_api, BrevoApiDelivery
end
