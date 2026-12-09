module Api
  class ContactsController < ApplicationController
    skip_before_action :authenticate_request

    def create
      contact = ContactMessage.new(contact_params)
      if contact.save
        render json: {
          success: true,
          message: "Thank you for reaching out. Our team will get back to you within 24 hours."
        }, status: :created
      else
        render json: { success: false, errors: contact.errors.full_messages }, status: :unprocessable_entity
      end
    end

    private

    def contact_params
      params.require(:contact).permit(:name, :email, :phone, :inquiry_type, :subject, :message)
    end
  end
end
