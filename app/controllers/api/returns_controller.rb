module Api
  class ReturnsController < ApplicationController
    before_action :set_return_request, only: [:show, :credit_note]

    def index
      returns = current_user.return_requests
                            .includes(:order, :credit_notes, return_items: :order_item, images_attachments: :blob)
                            .recent
                            .page(params[:page])
                            .per([[params.fetch(:per_page, 10).to_i, 1].max, 50].min)

      render json: {
        success: true,
        data: ActiveModelSerializers::SerializableResource.new(returns, each_serializer: ReturnRequestSerializer),
        pagination: {
          current_page: returns.current_page,
          total_pages: returns.total_pages,
          total_count: returns.total_count,
          per_page: returns.limit_value
        }
      }, status: :ok
    end

    def show
      render json: {
        success: true,
        data: ReturnRequestSerializer.new(@return_request).serializable_hash
      }, status: :ok
    end

    def create
      order = current_user.orders.find_by(order_number: params[:order_number]) || current_user.orders.find_by(id: params[:order_number])
      return render json: { success: false, errors: ["Order not found"] }, status: :not_found unless order

      req = ReturnProcessingService.create_request!(
        order: order,
        account: current_user,
        reason: params[:reason],
        comments: params[:comments],
        items_params: Array(params[:items]).map { |i| { order_item_id: i[:order_item_id], quantity: i[:quantity], condition: i[:condition] } },
        images: params[:images]
      )

      render json: {
        success: true,
        data: ReturnRequestSerializer.new(req).serializable_hash,
        message: "Return request #{req.return_number} submitted successfully"
      }, status: :created
    rescue ReturnProcessingService::ReturnError, ActiveRecord::RecordInvalid => e
      render json: { success: false, errors: [e.message] }, status: :unprocessable_entity
    end

    def credit_note
      cn = @return_request.credit_notes.first
      unless cn
        return render json: { success: false, errors: ["Credit note not yet issued for this return"] }, status: :not_found
      end

      pdf = InvoicePdfService.generate_credit_note_pdf(cn)
      send_data pdf,
                filename: "credit-note-#{cn.credit_note_number}.pdf",
                type: "application/pdf",
                disposition: "attachment"
    end

    private

    def set_return_request
      id = params[:id].to_s
      scope = current_user.return_requests.includes(:order, :credit_notes, return_items: :order_item, images_attachments: :blob)
      @return_request = scope.find_by(return_number: id) || scope.find_by(id: id)
      render json: { success: false, errors: ["Return request not found"] }, status: :not_found unless @return_request
    end
  end
end
