module Api
  class ContactsController < ApplicationController
    skip_before_action :authenticate_request

    def create
      contact = ContactMessage.new(contact_params)
      return render_record_errors(contact) unless contact.save

      render_success(nil, message: "Thank you for reaching out. Our team will get back to you within 24 hours.", status: :created)
    end

    private

    def contact_params
      params.require(:contact).permit(:name, :email, :phone, :inquiry_type, :subject, :message)
    end
  end
end
