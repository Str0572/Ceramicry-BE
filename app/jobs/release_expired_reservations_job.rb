class ReleaseExpiredReservationsJob < ApplicationJob
  queue_as :default

  def perform
    count = InventoryReservationService.release_expired!
    Rails.logger.info("[ReleaseExpiredReservationsJob] Released #{count} expired reservations") if count.positive?
  end
end
