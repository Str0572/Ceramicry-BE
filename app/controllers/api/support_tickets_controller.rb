module Api
  class SupportTicketsController < ApplicationController
    before_action :set_ticket, only: [ :show, :reply, :reopen ]

    def index
      tickets = current_user.support_tickets
                            .includes(:order, :messages, attachments_attachments: :blob)
                            .recent
                            .page(params[:page])
                            .per(per_page_param(10, 50))

      render_success(
        ActiveModelSerializers::SerializableResource.new(tickets, each_serializer: SupportTicketSerializer).as_json,
        meta: pagination_meta(tickets)
      )
    end

    def show
      render_success(SupportTicketSerializer.new(@ticket))
    end

    def create
      order = current_user.orders.find_by(order_number: params[:order_number].to_s) if params[:order_number].present?

      ticket = current_user.support_tickets.new(
        order: order,
        category: params[:category],
        subject: params[:subject],
        description: params[:description],
        priority: %w[low normal high].include?(params[:priority].to_s) ? params[:priority] : "normal"
      )
      ticket.attachments.attach(params[:attachments]) if params[:attachments].present?

      return render_record_errors(ticket) unless ticket.save

      AuditLog.record!(action: "ticket_created", resource: ticket, actor: current_user, after_data: { ticket_number: ticket.ticket_number })
      render_success(SupportTicketSerializer.new(ticket), message: "Support ticket #{ticket.ticket_number} created successfully", status: :created)
    end

    def reply
      # A closed ticket is final: the customer's message starts a new ticket instead.
      return reply_as_new_ticket if @ticket.status == "closed"

      # A reply on a resolved ticket means the problem is not solved, so it reopens.
      @ticket.reopen!(actor: current_user) if @ticket.status == "resolved"

      msg = @ticket.messages.new(sender: current_user, body: params[:body], internal_note: false)
      return render_record_errors(msg) unless msg.save

      render_success(SupportTicketSerializer.new(@ticket.reload), message: "Reply sent successfully", status: :created)
    end

    def reopen
      return render_error("Only resolved tickets can be reopened", code: "reopen_not_allowed") unless @ticket.can_reopen?

      @ticket.reopen!(actor: current_user, reason: params[:reason])
      render_success(SupportTicketSerializer.new(@ticket.reload), message: "Ticket reopened successfully")
    end

    def metadata
      render_success(
        categories: SupportTicket::CATEGORIES.map { |c| { value: c, label: c.humanize } },
        statuses: SupportTicket::STATUSES.map { |s| { value: s, label: s.humanize } },
        priorities: SupportTicket::PRIORITIES.map { |p| { value: p, label: p.humanize } }
      )
    end

    private

    def reply_as_new_ticket
      body = params[:body].to_s.strip
      ticket = current_user.support_tickets.new(
        order: @ticket.order,
        category: @ticket.category,
        subject: "Follow-up: #{@ticket.subject}".truncate(180),
        description: "#{body}\n\n(Follow-up to closed ticket #{@ticket.ticket_number})",
        priority: @ticket.priority
      )
      return render_record_errors(ticket) unless ticket.save

      AuditLog.record!(action: "ticket_created", resource: ticket, actor: current_user,
                       after_data: { ticket_number: ticket.ticket_number, follow_up_of: @ticket.ticket_number })
      render_success(SupportTicketSerializer.new(ticket),
                     message: "Ticket #{@ticket.ticket_number} was closed, so a new ticket #{ticket.ticket_number} has been created.",
                     status: :created)
    end

    def set_ticket
      @ticket = current_user.support_tickets.includes(:order, :messages, attachments_attachments: :blob)
                            .find_by(ticket_number: params[:ticket_number].to_s)
      render_error("Support ticket not found", status: :not_found, code: "not_found") unless @ticket
    end
  end
end
