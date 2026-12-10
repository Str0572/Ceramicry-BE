require "digest"

class RefreshTokenService
  REFRESH_TOKEN_TTL = 30.days
  # Two tabs (or a retried request) may present the same refresh token at the same time.
  # Within this window a just-rotated token is treated as a concurrent use, not as theft.
  ROTATION_GRACE = 30.seconds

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

    RefreshToken.transaction do
      token_record = RefreshToken.lock.find_by(token_digest: digest(raw_token))
      return nil unless token_record

      owner = token_record.tokenable
      return nil unless owner.respond_to?(:active_session_allowed?) ? owner.active_session_allowed? : owner.present?

      if token_record.active?
        new_raw_token = issue_for(owner, request: request)
        token_record.revoke!(replaced_by: digest(new_raw_token))
        return { owner: owner, refresh_token: new_raw_token }
      end

      if concurrent_reuse?(token_record)
        # Same token used twice within a few seconds: hand out a fresh token without killing the session family.
        return { owner: owner, refresh_token: issue_for(owner, request: request) }
      end

      # A long-revoked token was replayed: assume it was stolen and end every session.
      owner.revoke_all_tokens! if token_record.revoked_at.present?
      nil
    end
  end

  def self.revoke(raw_token)
    return false if raw_token.blank?

    token_record = RefreshToken.find_by(token_digest: digest(raw_token))
    return false unless token_record&.active?

    token_record.revoke!
    true
  end

  def self.concurrent_reuse?(token_record)
    token_record.revoked_at.present? &&
      token_record.replaced_by_digest.present? &&
      token_record.expires_at > Time.current &&
      token_record.revoked_at > ROTATION_GRACE.ago
  end
  private_class_method :concurrent_reuse?
end
