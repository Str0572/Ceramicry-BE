module Api
  class SubscribesController < ApplicationController
    skip_before_action :authenticate_request

    def create
      email = params[:email].to_s.strip.downcase
      subscribe = Subscribe.find_or_initialize_by(email: email)
      if subscribe.persisted?
        return render json: { success: true, message: "You are already subscribed to our newsletter." }, status: :ok
      end

      if subscribe.save
        render json: { success: true, data: subscribe, message: "Subscribed successfully!" }, status: :created
      else
        render json: { success: false, errors: subscribe.errors.full_messages }, status: :unprocessable_entity
      end
    end
  end
end
