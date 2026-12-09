class OfferBroadcastJob < ApplicationJob
  queue_as :default

  def perform(offer_id)
    offer = Offer.find_by(id: offer_id)
    return unless offer&.active?

    Account.where(status: true).find_each do |account|
      NotificationMailer.new_offer_created(account, offer).deliver_later
    end
  end
end
