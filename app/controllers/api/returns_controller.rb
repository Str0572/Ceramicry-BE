module Api
  class ReturnsController < ApplicationController
    before_action :set_return_request, only: [ :show, :credit_note ]

    def index
      returns = current_user.return_requests
                            .includes(:order, :credit_notes, return_items: :order_item, images_attachments: :blob)
                            .recent.page(params[:page]).per(per_page_param(10, 50))
      render_success(
        ActiveModelSerializers::SerializableResource.new(returns, each_serializer: ReturnRequestSerializer).as_json,
        meta: pagination_meta(returns)
      )
    end

    def show
      render_success(ReturnRequestSerializer.new(@return_request))
    end

    def create
      order = current_user.orders.find_by(order_number: params[:order_number].to_s)
      return render_error("Order not found", status: :not_found, code: "not_found") unless order

      req = ReturnProcessingService.create_request!(
        order: order,
        account: current_user,
        reason: params[:reason],
        comments: params[:comments],
        items_params: Array(params[:items]).map { |i| { order_item_id: i[:order_item_id], quantity: i[:quantity], condition: i[:condition] } },
        images: params[:images]
      )
      render_success(ReturnRequestSerializer.new(req), message: "Return request #{req.return_number} submitted successfully", status: :created)
    rescue ReturnProcessingService::ReturnError => e
      render_error(e.message, code: "return_failed")
    end

    def credit_note
      cn = @return_request.credit_notes.first
      return render_error("Credit note not yet issued for this return", status: :not_found, code: "not_found") unless cn

      send_data InvoicePdfService.generate_credit_note_pdf(cn),
                filename: "credit-note-#{cn.credit_note_number.tr('/', '-')}.pdf", type: "application/pdf", disposition: "attachment"
    end

    private

    def set_return_request
      @return_request = current_user.return_requests
                                    .includes(:order, :credit_notes, return_items: :order_item, images_attachments: :blob)
                                    .find_by(return_number: params[:return_number].to_s)
      render_error("Return request not found", status: :not_found, code: "not_found") unless @return_request
    end
  end
end
