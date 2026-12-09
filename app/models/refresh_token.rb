class RefreshToken < ApplicationRecord
  belongs_to :tokenable, polymorphic: true

  validates :token_digest, presence: true, uniqueness: true
  validates :expires_at, presence: true

  scope :active, -> { where(revoked_at: nil).where("expires_at > ?", Time.current) }

  def active?
    revoked_at.nil? && expires_at > Time.current
  end

  def revoke!(replaced_by: nil)
    update!(revoked_at: Time.current, replaced_by_digest: replaced_by)
  end
end
