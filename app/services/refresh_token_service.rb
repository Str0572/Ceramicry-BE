require "digest"

class RefreshTokenService
  REFRESH_TOKEN_TTL = 120.days

  def self.digest(raw_token)
    Digest::SHA256.hexdigest(raw_token.to_s)
  end

  def self.issue_for(record, request: nil)
    raw_token = SecureRandom.urlsafe_base64(48)
    record.refresh_tokens.create!(
      token_digest: digest(raw_token),
      expires_at: REFRESH_TOKEN_TTL.from_now,
      ip_address: request&.remote_ip,
      user_agent: request&.user_agent&.truncate(255)
    )
    raw_token
  end

  def self.rotate(raw_token, request: nil)
    return nil if raw_token.blank?

    token_record = RefreshToken.find_by(token_digest: digest(raw_token))
    return nil unless token_record

    owner = token_record.tokenable
    unless token_record.active?
      owner&.revoke_all_tokens! if token_record.revoked_at.present?
      return nil
    end

    return nil unless owner&.respond_to?(:active_session_allowed?) ? owner.active_session_allowed? : true

    new_raw_token = nil
    RefreshToken.transaction do
      new_raw_token = issue_for(owner, request: request)
      token_record.revoke!(replaced_by: digest(new_raw_token))
    end

    { owner: owner, refresh_token: new_raw_token }
  end

  def self.revoke(raw_token)
    return false if raw_token.blank?

    token_record = RefreshToken.find_by(token_digest: digest(raw_token))
    return false unless token_record&.active?

    token_record.revoke!
    true
  end
end
