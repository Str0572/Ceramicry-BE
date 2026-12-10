require "jwt"

module JwtToken
  extend ActiveSupport::Concern

  ACCESS_TOKEN_TTL = 15.minutes
  ALGORITHM = "HS256".freeze

  def self.secret_key
    key = ENV["JWT_SECRET_KEY"].presence || Rails.application.credentials.secret_key_base
    raise "JWT secret key is not configured" if key.blank?

    key
  end

  def self.encode(payload, exp = ACCESS_TOKEN_TTL.from_now)
    claims = payload.merge(
      exp: exp.to_i,
      iat: Time.current.to_i,
      jti: SecureRandom.uuid
    )
    JWT.encode(claims, secret_key, ALGORITHM)
  end

  def self.decode(token)
    raise JWT::DecodeError, "Token missing" if token.blank?

    decoded = JWT.decode(token, secret_key, true, { algorithm: ALGORITHM })[0]
    HashWithIndifferentAccess.new(decoded)
  end
end
