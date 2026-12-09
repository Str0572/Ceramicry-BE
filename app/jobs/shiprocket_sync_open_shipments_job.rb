class ShiprocketSyncOpenShipmentsJob < ApplicationJob
  queue_as :default

  def perform
    return unless BusinessSetting.current.shiprocket_enabled?

    ShiprocketShipment.open_for_sync.find_each do |shipment|
      ShiprocketSyncShipmentStatusJob.perform_later(shipment.id)
    end
  end
end
