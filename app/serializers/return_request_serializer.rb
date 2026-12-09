class ReturnRequestSerializer < ActiveModel::Serializer
  include Rails.application.routes.url_helpers

  attributes :id, :return_number, :order_number, :reason, :comments, :status,
             :inspection_status, :refund_amount, :approved_at, :received_at,
             :inspected_at, :refunded_at, :items, :images, :credit_note, :created_at

  def order_number
    object.order&.order_number
  end

  def items
    object.return_items.includes(:order_item).map do |ri|
      {
        id: ri.id,
        order_item_id: ri.order_item_id,
        product_name: ri.order_item&.product_name_with_variant || ri.order_item&.product_name,
        quantity: ri.quantity,
        condition: ri.condition,
        disposition: ri.disposition,
        refund_amount: ri.refund_amount.to_f
      }
    end
  end

  def images
    return [] unless object.images.attached?

    object.images.map do |img|
      Rails.application.routes.url_helpers.rails_blob_url(img, only_path: false)
    end
  end

  def credit_note
    cn = object.credit_notes.first
    return nil unless cn

    {
      credit_note_number: cn.credit_note_number,
      total_amount: cn.total_amount.to_f,
      issued_at: cn.issued_at
    }
  end
end
