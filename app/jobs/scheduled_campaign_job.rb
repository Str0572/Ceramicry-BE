class ScheduledCampaignJob < ApplicationJob
  queue_as :default

  def perform
    now = Time.current
    MarketingCampaign.where("ends_at IS NOT NULL AND ends_at < ? AND active = ?", now, true)
                     .update_all(active: false, updated_at: now)
    AutomaticDiscount.where("ends_at IS NOT NULL AND ends_at < ? AND active = ?", now, true)
                     .update_all(active: false, updated_at: now)
  end
end
