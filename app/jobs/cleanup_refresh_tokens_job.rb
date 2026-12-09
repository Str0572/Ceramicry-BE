class CleanupRefreshTokensJob < ApplicationJob
  queue_as :default

  def perform
    RefreshToken.where("expires_at < ? OR (revoked_at IS NOT NULL AND revoked_at < ?)", Time.current, 7.days.ago).delete_all
  end
end
