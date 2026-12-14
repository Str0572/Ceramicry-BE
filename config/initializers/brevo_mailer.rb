require_relative "../../app/services/brevo_api_delivery"

ActionMailer::Base.add_delivery_method :brevo_api, BrevoApiDelivery
