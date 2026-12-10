class OrderTrackingChannel < ApplicationCable::Channel
  def subscribed
    order = Order.find_by(order_number: params[:order_number].to_s)
    return reject unless order && authorized_for?(order)

    stream_for order
  end

  def self.broadcast_order(order)
    return unless order

    broadcast_to(order, OrderTrackingPresenter.new(order).as_json)
  rescue StandardError => e
    Rails.logger.warn("[OrderTrackingChannel] broadcast failed for #{order&.order_number}: #{e.message}")
  end

  private

  def authorized_for?(order)
    return true if current_actor.is_a?(Account) && order.account_id == current_actor.id

    false
  end
end
