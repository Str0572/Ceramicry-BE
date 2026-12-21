# Cash-on-delivery orders need a code sent to the customer's email before they are placed.
# The code lives only in the cache (never in the database), expires in 10 minutes, can be tried
# 5 times, and a new one can be requested once a minute. After a correct code the customer has
# 15 minutes to place the order; placing it uses the verification up.
class CodVerificationService
  CODE_TTL = 10.minutes
  VERIFIED_TTL = 15.minutes
  RESEND_AFTER = 1.minute
  MAX_ATTEMPTS = 5

  class << self
    def send_code!(account)
      return :too_soon unless Rails.cache.write(key(account, :cooldown), true, expires_in: RESEND_AFTER, unless_exist: true)

      code = SecureRandom.random_number(100_000..999_999).to_s
      Rails.cache.write(key(account, :code), { digest: digest(account, code), attempts: 0 }, expires_in: CODE_TTL)
      Rails.cache.delete(key(account, :verified))
      NotificationMailer.otp_notification(
        account.email,
        "Verify Your COD Order - OTP",
        "Please use the OTP below to verify your Cash on Delivery order.",
        code,
        valid_for: "10 minutes",
        footnote: "If you did not place this order, no action is needed and you may ignore this email."
      ).deliver_later
      :sent
    end

    def verify!(account, code)
      state = Rails.cache.read(key(account, :code))
      return :expired if state.nil?
      return :locked if state[:attempts] >= MAX_ATTEMPTS

      provided = digest(account, code.to_s.strip)
      if ActiveSupport::SecurityUtils.secure_compare(state[:digest], provided)
        Rails.cache.delete(key(account, :code))
        Rails.cache.write(key(account, :verified), true, expires_in: VERIFIED_TTL)
        :verified
      else
        Rails.cache.write(key(account, :code), state.merge(attempts: state[:attempts] + 1), expires_in: CODE_TTL)
        :invalid
      end
    end

    def verified?(account)
      Rails.cache.read(key(account, :verified)) == true
    end

    def consume!(account)
      Rails.cache.delete(key(account, :verified))
    end

    private

    def key(account, part)
      "cod_verification/#{account.id}/#{part}"
    end

    def digest(account, code)
      OpenSSL::HMAC.hexdigest("SHA256", Rails.application.secret_key_base, "cod|#{account.id}|#{code}")
    end
  end
end
