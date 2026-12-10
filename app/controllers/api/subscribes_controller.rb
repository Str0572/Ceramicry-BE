module Api
  # Double opt-in newsletter. The response never reveals whether an email was already subscribed.
  class SubscribesController < ApplicationController
    skip_before_action :authenticate_request

    GENERIC_MESSAGE = "Please check your inbox and click the link to confirm your subscription.".freeze

    def create
      email = params[:email].to_s.strip.downcase
      return render_error("Please enter a valid email address", code: "invalid_email", field: "email") unless email.match?(Subscribe::EMAIL_REGEX)

      subscribe = Subscribe.find_or_initialize_by(email: email)
      if subscribe.new_record?
        subscribe.save!
        subscribe.send_confirmation!
      elsif !subscribe.confirmed? && (subscribe.confirmation_sent_at.nil? || subscribe.confirmation_sent_at < 10.minutes.ago)
        subscribe.update_columns(unsubscribed_at: nil, confirmed_at: nil, confirmation_sent_at: Time.current)
        subscribe.send_confirmation!
      end

      render_success(nil, message: GENERIC_MESSAGE, status: :accepted)
    end

    def confirm
      subscribe = Subscribe.find_by(confirmation_token: params[:token].to_s)
      return render_error("This confirmation link is invalid or has expired", status: :not_found, code: "invalid_token") unless subscribe && params[:token].present?

      subscribe.update_columns(confirmed_at: subscribe.confirmed_at || Time.current, unsubscribed_at: nil)
      render_success(nil, message: "Thank you! Your newsletter subscription is confirmed.")
    end

    def unsubscribe
      subscribe = Subscribe.find_by(unsubscribe_token: params[:token].to_s)
      return render_error("This unsubscribe link is invalid", status: :not_found, code: "invalid_token") unless subscribe && params[:token].present?

      subscribe.update_columns(unsubscribed_at: Time.current)
      render_success(nil, message: "You have been unsubscribed and will not receive further newsletters.")
    end
  end
end
