# Tracking payload shared by GET /orders/:order_number/track and the OrderTrackingChannel broadcast.
class OrderTrackingPresenter
  def initialize(order)
    @order = order
  end

  def milestones
    OrderStatus::MILESTONES.map do |m|
      record = @order.order_statuses.select { |s| s.status == m[:key] }.min_by(&:created_at)
      m.slice(:key, :name, :explanation, :index).merge(reached: record.present?, reached_at: record&.created_at, notes: record&.notes)
    end
  end

  def as_json(*)
    OrderSerializer.new(@order).as_json.merge(
      milestones: milestones,
      can_cancel: @order.can_be_cancelled?,
      can_return: @order.can_be_returned?
    )
  end
end
