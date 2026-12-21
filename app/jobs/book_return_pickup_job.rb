class BookReturnPickupJob < ApplicationJob
  queue_as :default

  retry_on ShiprocketService::TransientError, wait: 30.seconds, attempts: 3

  def perform(return_request_id)
    rr = ReturnRequest.find_by(id: return_request_id)
    return unless rr&.status == "approved" && rr.return_awb_code.blank?

    ReturnPickupService.book!(return_request: rr)
  rescue ReturnPickupService::PickupError
    nil # recorded on the return request and alerted; admin can retry from the admin page
  end
end
