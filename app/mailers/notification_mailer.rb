class NotificationMailer < ApplicationMailer
  default from: "Ceramicry <ceramicry@gmail.com>"

  def email_otp_send
    @account = params[:account]
    @otp = params[:otp] || @account.otp_pin

    mail(to: @account.email, subject: "Password Reset OTP - Ceramicry")
  end

  def email_verification_otp
    @account = params[:account]
    @otp = params[:otp]

    mail(to: @account.email, subject: "Verify Your Email Address - Ceramicry")
  end

  def newsletter_confirmation(subscribe)
    @subscribe = subscribe
    @confirm_url = "#{frontend_url}/newsletter/confirm?token=#{subscribe.confirmation_token}"
    @unsubscribe_url = "#{frontend_url}/newsletter/unsubscribe?token=#{subscribe.unsubscribe_token}"
    mail(to: subscribe.email, subject: "Confirm Your Newsletter Subscription - Ceramicry")
  end

  def order_created(user, order)
    @user = user
    @order = order
    @frontend_url = frontend_url
    mail(to: @user.email, subject: "Order Confirmation - ##{@order.order_number}")
  end

  def payment_confirmed(user, order, payment_ref = nil)
    @user = user
    @order = order
    @payment_ref = payment_ref
    @frontend_url = frontend_url
    mail(to: @user.email, subject: "Payment Received - Order ##{@order.order_number}")
  end

  def order_status_updated(user, order, status)
    @user = user
    @order = order
    @status = status
    @shipment = order.shiprocket_shipment
    @frontend_url = frontend_url

    if @status.to_s == "shipped" && @order.invoice_number.present?
      begin
        pdf = InvoicePdfService.generate_invoice_pdf(@order)
        attachments["invoice-#{@order.invoice_number.tr('/', '-')}.pdf"] = {
          mime_type: "application/pdf",
          content: pdf
        }
      rescue => e
        Rails.logger.warn("[NotificationMailer] Could not attach invoice PDF for #{@order.order_number}: #{e.message}")
      end
    end

    mail(to: @user.email, subject: "Order Update - ##{@order.order_number}: #{status.humanize}")
  end

  def account_created(user)
    @user = user
    mail(to: @user.email, subject: "Welcome to Ceramicry - Your Account Is Ready")
  end

  def password_updated(user)
    @user = user
    mail(to: @user.email, subject: "Security Notice - Your Password Was Changed")
  end

  def new_offer_created(user, offer)
    @user = user
    @offer = offer
    mail(to: @user.email, subject: "Exclusive Offer - Use Code #{@offer.code}")
  end

  # One-time passwords (COD order, delivery handover): the OTP is shown in a highlighted box.
  def otp_notification(email, subject, intro, otp, valid_for: nil, footnote: nil)
    @intro = intro
    @otp = otp
    @valid_for = valid_for
    @footnote = footnote
    mail(to: email, subject: subject)
  end

  def generic_notification(email, title, message, action_url = nil)
    @title = title
    @message = message
    @action_url = action_url
    @frontend_url = frontend_url
    mail(to: email, subject: title)
  end

  # Goes to the owner's inbox; replying to the mail answers the customer directly.
  def contact_message_received(contact)
    @contact = contact
    inbox = ENV["SUPPORT_INBOX_EMAIL"].presence || BusinessSetting.current.support_email
    mail(to: inbox, reply_to: contact.email, subject: "New Website Enquiry - #{contact.subject} (#{contact.inquiry_type.to_s.humanize})")
  end

  private

  def frontend_url
    ENV.fetch("FRONTEND_URL", "http://ceramicry.pages.dev").split(",").first.to_s.strip.chomp("/")
  end
end
