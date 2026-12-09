class OrderTrackingChannel < ApplicationCable::Channel
  def subscribed
    order = Order.find_by(order_number: params[:order_number].to_s)
    return reject unless order && authorized_for?(order)

    stream_for order
  end

  def self.broadcast_order(order)
    return unless order

    milestones = OrderStatus::MILESTONES.map do |m|
      status_record = order.order_statuses.select { |s| s.status == m[:key] }.min_by(&:created_at)
      {
        key: m[:key],
        name: m[:name],
        explanation: m[:explanation],
        index: m[:index],
        reached: !!status_record,
        reached_at: status_record&.created_at,
        notes: status_record&.notes
      }
    end

    sr = order.shiprocket_shipment
    broadcast_to(order, {
      order_number: order.order_number,
      status: order.status,
      payment_status: order.payment_status,
      estimated_delivery: order.estimated_delivery,
      ndr_status: order.ndr_status,
      ndr_reason: order.ndr_reason,
      rto_status: order.rto_status,
      can_cancel: order.can_be_cancelled?,
      can_return: order.can_be_returned?,
      milestones: milestones,
      tracking_events: order.shipment_tracking_events.recent.limit(30).map do |ev|
        {
          id: ev.id,
          status: ev.sr_status,
          normalized_status: ev.normalized_status,
          description: ev.description,
          location: ev.location,
          event_time: ev.event_time
        }
      end,
      shiprocket: sr.present? ? {
        awb_code: sr.awb_code,
        courier_name: sr.courier_name,
        status: sr.status,
        tracking_url: sr.tracking_url,
        last_status: sr.last_shiprocket_status,
        last_synced_at: sr.last_synced_at,
        pickup_status: sr.pickup_status,
        pickup_scheduled_date: sr.pickup_scheduled_date,
        estimated_delivery_date: sr.estimated_delivery_date
      } : nil
    })
  end

  private

  def authorized_for?(order)
    return true if current_actor.is_a?(Account) && order.account_id == current_actor.id

    false
  end
end
