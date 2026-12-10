class SupportTicketSerializer < ActiveModel::Serializer
  include Rails.application.routes.url_helpers

  attributes :id, :ticket_number, :category, :subject, :description, :status, :priority,
             :order_number, :first_responded_at, :resolved_at, :closed_at,
             :can_reopen, :attachments, :messages, :created_at, :updated_at

  def order_number
    object.order&.order_number
  end

  def can_reopen
    object.can_reopen?
  end

  def attachments
    return [] unless object.attachments.attached?

    object.attachments.map do |file|
      {
        id: file.id,
        filename: file.filename.to_s,
        content_type: file.content_type,
        url: file.image? ? ImageUrl.for(file, width: 1600) : Rails.application.routes.url_helpers.rails_blob_url(file, only_path: false)
      }
    end
  end

  # NEVER expose internal admin notes to customers!
  def messages
    object.public_messages.includes(:sender).map do |m|
      {
        id: m.id,
        body: m.body,
        sender_type: m.sender_type == "AdminUser" ? "support" : "customer",
        sender_name: m.sender_name,
        created_at: m.created_at
      }
    end
  end
end
