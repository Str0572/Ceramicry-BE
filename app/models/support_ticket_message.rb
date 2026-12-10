class SupportTicketMessage < ApplicationRecord
  belongs_to :support_ticket
  belongs_to :sender, polymorphic: true

  validates :body, presence: true, length: { minimum: 1, maximum: 5000 }

  after_create_commit :update_ticket_tracking_and_notify

  def sender_name
    if sender.is_a?(AdminUser)
      "Ceramicry Support"
    else
      sender&.try(:full_name) || "Customer"
    end
  end

  private

  def update_ticket_tracking_and_notify
    return if internal_note?

    if sender.is_a?(AdminUser)
      updates = {}
      updates[:first_responded_at] = Time.current if support_ticket.first_responded_at.nil?
      updates[:status] = "waiting_for_customer" if %w[open in_progress waiting_for_support].include?(support_ticket.status)
      support_ticket.update!(updates) if updates.any?

      NotificationService.notify(
        account: support_ticket.account,
        event_type: "support_ticket_replied",
        title: "New Reply on Ticket ##{support_ticket.ticket_number}",
        message: body.truncate(140),
        notifiable: support_ticket,
        action_url: "/support/#{support_ticket.ticket_number}",
        idempotency_key: "ticket_reply_#{id}"
      )
    elsif sender.is_a?(Account)
      if support_ticket.status == "waiting_for_customer"
        support_ticket.update!(status: "waiting_for_support")
      end
      AlertService.notify(
        title: "Customer Reply on Ticket ##{support_ticket.ticket_number}",
        message: "#{sender.full_name.presence || sender.email}: #{body.truncate(160)}",
        severity: "info",
        context: { ticket_number: support_ticket.ticket_number }
      )
    end
  end
end
