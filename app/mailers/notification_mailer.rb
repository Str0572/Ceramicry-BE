class NotificationMailer < ApplicationMailer
  default from: ENV.fetch("MAILER_FROM", "no-reply@ceramicry.in")

  def email_otp_send
    @account = params[:account]
    @otp = params[:otp] || @account.otp_pin

    mail(to: @account.email, subject: "Your Ceramicry password reset OTP")
  end

  def email_verification_otp
    @account = params[:account]
    @otp = params[:otp]

    mail(to: @account.email, subject: "Verify your Ceramicry email address")
  end

  def newsletter_confirmation(subscribe)
    @subscribe = subscribe
    @confirm_url = "#{frontend_url}/newsletter/confirm?token=#{subscribe.confirmation_token}"
    @unsubscribe_url = "#{frontend_url}/newsletter/unsubscribe?token=#{subscribe.unsubscribe_token}"
    mail(to: subscribe.email, subject: "Confirm your Ceramicry newsletter subscription")
  end

  def order_created(user, order)
    @user = user
    @order = order
    @frontend_url = frontend_url
    mail(to: @user.email, subject: "Your Order ##{@order.order_number} has been placed!")
  end

  def payment_confirmed(user, order, payment_ref = nil)
    @user = user
    @order = order
    @payment_ref = payment_ref
    @frontend_url = frontend_url
    mail(to: @user.email, subject: "Payment Confirmed for Order ##{@order.order_number}")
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

    mail(to: @user.email, subject: "Order ##{@order.order_number} is now #{status.humanize}")
  end

  def account_created(user)
    @user = user
    mail(to: @user.email, subject: "Welcome to Ceramicry! Your account is created")
  end

  def password_updated(user)
    @user = user
    mail(to: @user.email, subject: "Your Ceramicry password has been updated")
  end

  def new_offer_created(user, offer)
    @user = user
    @offer = offer
    mail(to: @user.email, subject: "New Offer: #{@offer.code}")
  end

  def generic_notification(email, title, message, action_url = nil)
    @title = title
    @message = message
    @action_url = action_url
    @frontend_url = frontend_url
    mail(to: email, subject: title)
  end

  private

  def frontend_url
    ENV.fetch("FRONTEND_URL", "http://localhost:3001").split(",").first.to_s.strip.chomp("/")
  end
end
