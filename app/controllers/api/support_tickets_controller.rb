module Api
  class SupportTicketsController < ApplicationController
    before_action :set_ticket, only: [:show, :reply, :reopen]

    def index
      tickets = current_user.support_tickets
                            .includes(:order, :messages, attachments_attachments: :blob)
                            .recent
                            .page(params[:page])
                            .per([[params.fetch(:per_page, 10).to_i, 1].max, 50].min)

      render json: {
        success: true,
        data: ActiveModelSerializers::SerializableResource.new(tickets, each_serializer: SupportTicketSerializer),
        pagination: {
          current_page: tickets.current_page,
          total_pages: tickets.total_pages,
          total_count: tickets.total_count,
          per_page: tickets.limit_value
        }
      }, status: :ok
    end

    def show
      render json: {
        success: true,
        data: SupportTicketSerializer.new(@ticket).serializable_hash
      }, status: :ok
    end

    def create
      order = if params[:order_number].present?
                current_user.orders.find_by(order_number: params[:order_number]) || current_user.orders.find_by(id: params[:order_number])
              end

      ticket = current_user.support_tickets.new(
        order: order,
        category: params[:category],
        subject: params[:subject],
        description: params[:description],
        priority: %w[low normal high].include?(params[:priority].to_s) ? params[:priority] : "normal"
      )
      ticket.attachments.attach(params[:attachments]) if params[:attachments].present?

      if ticket.save
        AuditLog.record!(action: "ticket_created", resource: ticket, actor: current_user, after_data: { ticket_number: ticket.ticket_number })
        render json: {
          success: true,
          data: SupportTicketSerializer.new(ticket).serializable_hash,
          message: "Support ticket #{ticket.ticket_number} created successfully"
        }, status: :created
      else
        render json: { success: false, errors: ticket.errors.full_messages }, status: :unprocessable_entity
      end
    end

    def reply
      if @ticket.status == "closed"
        return render json: { success: false, errors: ["Closed tickets cannot receive replies. Please open a new ticket."] }, status: :unprocessable_entity
      end

      msg = @ticket.messages.new(sender: current_user, body: params[:body], internal_note: false)
      if msg.save
        render json: {
          success: true,
          data: SupportTicketSerializer.new(@ticket.reload).serializable_hash,
          message: "Reply sent successfully"
        }, status: :created
      else
        render json: { success: false, errors: msg.errors.full_messages }, status: :unprocessable_entity
      end
    end

    def reopen
      unless @ticket.can_reopen?
        return render json: { success: false, errors: ["Only resolved tickets can be reopened"] }, status: :unprocessable_entity
      end

      @ticket.reopen!(actor: current_user, reason: params[:reason])
      render json: {
        success: true,
        data: SupportTicketSerializer.new(@ticket.reload).serializable_hash,
        message: "Ticket reopened successfully"
      }, status: :ok
    end

    def metadata
      render json: {
        success: true,
        data: {
          categories: SupportTicket::CATEGORIES.map { |c| { value: c, label: c.humanize } },
          statuses: SupportTicket::STATUSES.map { |s| { value: s, label: s.humanize } },
          priorities: SupportTicket::PRIORITIES.map { |p| { value: p, label: p.humanize } }
        }
      }, status: :ok
    end

    private

    def set_ticket
      id = params[:id].to_s
      scope = current_user.support_tickets.includes(:order, :messages, attachments_attachments: :blob)
      @ticket = scope.find_by(ticket_number: id) || scope.find_by(id: id)
      render json: { success: false, errors: ["Support ticket not found"] }, status: :not_found unless @ticket
    end
  end
end
