require "base64"

class BrevoApiDelivery
  ENDPOINT = "https://api.brevo.com/v3/smtp/email".freeze
  DEFAULT_VERIFIED_SENDER = "ceramicry@gmail.com".freeze

  attr_reader :settings

  def initialize(settings = {})
    @settings = settings || {}
  end

  def deliver!(mail)
    api_key = settings[:api_key].presence || ENV["SMTP_API_KEY"].presence
    raise "SMTP_API_KEY is missing for Brevo API delivery" if api_key.blank?

    sender_email, parsed_name = resolve_sender(mail)
    sender_name = settings[:sender_name].presence || ENV["MAILER_FROM_NAME"].presence || parsed_name || "Ceramicry"

    to_list = Array(mail.to).compact_blank.map { |addr| { email: addr } }
    raise "No recipient email address specified" if to_list.empty?

    html_body, text_body = extract_bodies(mail)

    payload = {
      sender: { name: sender_name, email: sender_email },
      to: to_list,
      subject: mail.subject.to_s
    }
    payload[:cc] = Array(mail.cc).compact_blank.map { |addr| { email: addr } } if mail.cc.present?
    payload[:bcc] = Array(mail.bcc).compact_blank.map { |addr| { email: addr } } if mail.bcc.present?
    payload[:replyTo] = { email: mail.reply_to.first } if mail.reply_to.present?
    payload[:htmlContent] = html_body if html_body.present?
    payload[:textContent] = text_body if text_body.present?
    payload[:textContent] = mail.body.decoded.to_s if payload[:htmlContent].blank? && payload[:textContent].blank?

    if mail.attachments.any?
      payload[:attachment] = mail.attachments.map do |att|
        {
          name: att.filename,
          content: Base64.strict_encode64(att.body.decoded)
        }
      end
    end

    response = HTTParty.post(
      ENDPOINT,
      headers: {
        "api-key" => api_key,
        "Content-Type" => "application/json",
        "accept" => "application/json"
      },
      body: payload.to_json,
      timeout: 15
    )

    return response if response.success?

    raise "Brevo API delivery failed (#{response.code}): #{response.body.to_s.truncate(400)}"
  end

  private

  def resolve_sender(mail)
    explicit = ENV["BREVO_SENDER_EMAIL"].presence || ENV["MAILER_FROM"].presence
    addr_obj = mail[:from]&.addrs&.first
    display_name = addr_obj&.display_name.presence
    email = explicit.presence || addr_obj&.address.presence || Array(mail.from).first.to_s.strip.presence
    email = DEFAULT_VERIFIED_SENDER if email.blank? || email == "no-reply@ceramicry.in"
    [ email, display_name ]
  end

  def extract_bodies(mail)
    if mail.multipart?
      html = mail.html_part&.decoded.presence
      text = mail.text_part&.decoded.presence
      [ html, text ]
    elsif mail.content_type.to_s.include?("text/html")
      [ mail.body.decoded.to_s, nil ]
    else
      [ nil, mail.body.decoded.to_s ]
    end
  end
end
