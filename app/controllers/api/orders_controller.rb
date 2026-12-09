module Api
  class OrdersController < ApplicationController
    before_action :authenticate_request, except: [:cashfree_return]
    before_action :set_order, only: [:show, :cancel, :cancel_items, :request_return, :track, :add_notes, :retry_payment, :reorder, :invoice]
    skip_before_action :verify_authenticity_token

    def index
      @orders = current_user.orders
                            .includes(order_relations)
                            .recent
                            .page(params[:page])
                            .per([[params.fetch(:per_page, 10).to_i, 1].max, 50].min)

      render json: {
        success: true,
        data: ActiveModelSerializers::SerializableResource.new(@orders, each_serializer: OrderSerializer),
        pagination: {
          current_page: @orders.current_page,
          total_pages: @orders.total_pages,
          total_count: @orders.total_count,
          per_page: @orders.limit_value
        },
        message: @orders.any? ? "Orders fetched successfully" : "No orders found"
      }, status: :ok
    end

    def show
      render json: {
        success: true,
        data: OrderSerializer.new(@order).serializable_hash,
        message: "Order details fetched successfully"
      }, status: :ok
    end

    def checkout
      unless current_user.cart&.cart_items&.any?
        return render json: { success: false, errors: ["Cart is empty"] }, status: :unprocessable_entity
      end

      unless params[:shipping_address_id].present? && params[:billing_address_id].present?
        return render json: { success: false, errors: ["Shipping and billing addresses are required"] }, status: :unprocessable_entity
      end

      case params[:payment_method].to_s
      when "cash_on_delivery"
        handle_cod_checkout
      when "online_payment"
        handle_cashfree_checkout
      else
        render json: { success: false, errors: ["Invalid payment method. Only COD and Online Payment are supported."] }, status: :unprocessable_entity
      end
    end

    def retry_payment
      unless @order.online_payment? && @order.status.in?(%w[pending pending_payment payment_failed]) && @order.payment_status.in?(%w[payment_pending failed])
        return render json: { success: false, errors: ["This order is not eligible for payment retry"] }, status: :unprocessable_entity
      end

      if @order.inventory_reservations.active_unexpired.empty? && !StockMovement.exists?(order_id: @order.id, movement_type: "order_deduction")
        begin
          InventoryReservationService.reserve_for_order!(account: current_user, order: @order, items: @order.order_items.includes(:product, :variant))
        rescue InventoryReservationService::InsufficientStockError => e
          return render json: { success: false, errors: [e.message] }, status: :unprocessable_entity
        end
      end

      session_data = build_cashfree_session(@order)
      render json: {
        success: true,
        data: session_data,
        message: "Payment session ready"
      }, status: :ok
    rescue CashfreeService::Error => e
      render json: { success: false, errors: [e.message] }, status: :unprocessable_entity
    end

    def reorder
      item_ids = params[:order_item_ids].presence
      result = ReorderService.reorder(account: current_user, order: @order, order_item_ids: item_ids)

      render json: {
        success: result[:added_items].any?,
        data: result,
        message: result[:added_items].any? ? "Items added to cart at current prices" : "No eligible items available to reorder"
      }, status: result[:added_items].any? ? :ok : :unprocessable_entity
    end

    def invoice
      pdf_data = InvoicePdfService.generate_invoice_pdf(@order)
      send_data pdf_data,
                filename: "invoice-#{@order.order_number}.pdf",
                type: "application/pdf",
                disposition: "attachment"
    end

    def cancel
      unless @order.can_be_cancelled?
        return render json: { success: false, errors: ["Order cannot be cancelled at this stage"] }, status: :unprocessable_entity
      end

      if @order.update_status!("cancelled", notes: params[:notes].presence || "Cancelled by customer", created_by: current_user)
        render json: {
          success: true,
          data: OrderSerializer.new(@order.reload).serializable_hash,
          message: "Order cancelled successfully"
        }, status: :ok
      else
        render json: { success: false, errors: @order.errors.full_messages }, status: :unprocessable_entity
      end
    end

    def cancel_items
      items = Array(params[:items]).map do |entry|
        { order_item_id: entry[:order_item_id], quantity: entry[:quantity] }
      end
      if items.empty?
        return render json: { success: false, errors: ["Please select at least one item to cancel"] }, status: :unprocessable_entity
      end

      OrderModificationService.cancel_items!(
        order: @order,
        item_cancellations: items,
        actor: current_user,
        reason: params[:reason].presence || "Customer cancelled items"
      )

      render json: {
        success: true,
        data: OrderSerializer.new(@order.reload).serializable_hash,
        message: "Selected items cancelled successfully"
      }, status: :ok
    rescue OrderModificationService::ModificationError, ActiveRecord::RecordNotFound => e
      render json: { success: false, errors: [e.message] }, status: :unprocessable_entity
    end

    def request_return
      unless @order.can_be_returned?
        return render json: { success: false, errors: ["Order cannot be returned. Return window expired or not delivered yet."] }, status: :unprocessable_entity
      end

      if params[:items].present? || params[:reason].present?
        req = ReturnProcessingService.create_request!(
          order: @order,
          account: current_user,
          reason: params[:reason].presence || params[:notes].presence || "Return requested by customer",
          comments: params[:notes],
          items_params: Array(params[:items]).map { |i| { order_item_id: i[:order_item_id], quantity: i[:quantity], condition: i[:condition] } },
          images: params[:images]
        )
        render json: {
          success: true,
          data: OrderSerializer.new(@order.reload).serializable_hash,
          return_request: ReturnRequestSerializer.new(req).serializable_hash,
          message: "Return requested successfully"
        }, status: :ok
      elsif @order.update_status!("returned", notes: params[:notes].presence || "Return requested by customer", created_by: current_user)
        render json: {
          success: true,
          data: OrderSerializer.new(@order.reload).serializable_hash,
          message: "Return requested successfully"
        }, status: :ok
      else
        render json: { success: false, errors: @order.errors.full_messages }, status: :unprocessable_entity
      end
    rescue ReturnProcessingService::ReturnError, ActiveRecord::RecordInvalid => e
      render json: { success: false, errors: [e.message] }, status: :unprocessable_entity
    end

    def track
      milestones = OrderStatus::MILESTONES.map do |m|
        status_record = @order.order_statuses.select { |s| s.status == m[:key] }.min_by(&:created_at)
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

      sr = @order.shiprocket_shipment
      render json: {
        success: true,
        data: {
          order: OrderSerializer.new(@order).serializable_hash.merge(
            milestones: milestones,
            can_cancel: @order.can_be_cancelled?,
            can_return: @order.can_be_returned?,
            estimated_delivery: @order.estimated_delivery,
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
          )
        },
        message: "Order tracking information fetched successfully"
      }, status: :ok
    end

    def add_notes
      if params[:notes].blank?
        return render json: { success: false, errors: ["Notes cannot be blank"] }, status: :unprocessable_entity
      end

      if @order.add_status_notes(params[:notes], created_by: current_user)
        render json: {
          success: true,
          data: OrderSerializer.new(@order.reload).serializable_hash,
          message: "Notes added successfully"
        }, status: :ok
      else
        render json: { success: false, errors: @order.errors.full_messages }, status: :unprocessable_entity
      end
    end

    def status_options
      render json: {
        success: true,
        data: {
          order_statuses: Order.statuses.keys.map { |status| { value: status, label: status.humanize } },
          payment_statuses: Order.payment_statuses.keys.map { |status| { value: status, label: status.humanize } },
          payment_methods: Order.payment_methods.keys.map { |method| { value: method, label: method.humanize } }
        },
        message: "Status options fetched successfully"
      }, status: :ok
    end

    def order_review
      unless current_user.cart&.cart_items&.any?
        return render json: { success: false, errors: ["Cart is empty"] }, status: :unprocessable_entity
      end

      unless params[:shipping_address_id].present? && params[:billing_address_id].present?
        return render json: { success: false, errors: ["Shipping and billing addresses are required"] }, status: :unprocessable_entity
      end

      service = CheckoutService.new(
        account_id: current_user.id,
        shipping_address_id: params[:shipping_address_id],
        billing_address_id: params[:billing_address_id],
        payment_method: params[:payment_method].presence || "cash_on_delivery",
        notes: params[:notes],
        offer_code: params[:offer_code]
      )

      summary = service.preview_summary
      unless summary
        return render json: { success: false, errors: service.errors.full_messages }, status: :unprocessable_entity
      end

      serialized_items = summary[:items].map { |item| CartItemSerializer.new(item).as_json }

      render json: {
        success: true,
        data: {
          items: serialized_items,
          subtotal: summary[:subtotal],
          tax_amount: summary[:tax_amount],
          cgst_amount: summary[:cgst_amount],
          sgst_amount: summary[:sgst_amount],
          igst_amount: summary[:igst_amount],
          gst_type: summary[:gst_type],
          place_of_supply: summary[:place_of_supply],
          shipping_amount: summary[:shipping_amount],
          discount_amount: summary[:discount_amount],
          automatic_discount_amount: summary[:automatic_discount_amount],
          total_amount: summary[:total_amount]
        },
        message: "Order review calculated successfully"
      }, status: :ok
    end

    def cashfree_return
      order_number = (params[:order_id] || params[:orderNumber]).to_s.strip
      token = params[:token].to_s

      if order_number.blank? || token.blank?
        return render json: { success: false, errors: ["Missing payment verification parameters"] }, status: :bad_request
      end

      decoded = JwtToken.decode(token).symbolize_keys
      unless decoded[:purpose] == "cashfree_checkout" && decoded[:temp_order_number] == order_number
        return render json: { success: false, errors: ["Invalid payment session token"] }, status: :unauthorized
      end

      account_id = decoded[:account_id] || decoded[:user_id]
      order = Order.find_by(order_number: order_number, account_id: account_id)

      service = CashfreeService.new
      verified = service.verify_payment(order_number)
      order_status = verified["order_status"].to_s.downcase
      paid_amount = verified["order_amount"].to_d
      expected_amount = (order ? order.total_amount : decoded[:expected_total_amount]).to_d

      unless %w[paid success].include?(order_status)
        if order && order.payment_status == "payment_pending"
          order.update!(payment_status: "failed")
          PaymentLedgerService.record_failure!(order: order, gateway: "cashfree", gateway_response: verified)
          InventoryReservationService.release_for_order!(order: order, status: "released")
        end
        return render json: { success: false, errors: ["Payment was not completed"] }, status: :payment_required
      end

      if (paid_amount - expected_amount).abs > 0.01.to_d
        Rails.logger.error("[PAYMENT MISMATCH] order=#{order_number} expected=#{expected_amount} paid=#{paid_amount}")
        return render json: { success: false, errors: ["Payment amount verification failed"] }, status: :unprocessable_entity
      end

      if order
        order.with_lock do
          PaymentLedgerService.record_success!(
            order: order,
            gateway: "cashfree",
            gateway_payment_id: verified["cf_order_id"]&.to_s,
            amount: paid_amount,
            gateway_response: verified,
            idempotency_key: "cf_return_#{order.order_number}"
          )
          order.update!(payment_status: "paid") unless order.payment_status == "paid"
          if order.status.in?(%w[pending pending_payment payment_failed])
            order.update_status!("confirmed", notes: "Online payment confirmed via Cashfree.", created_by: order.account)
          end
        end

        return render json: {
          success: true,
          order_number: order.order_number,
          total_amount: order.total_amount,
          message: "Order placed and payment verified successfully"
        }, status: :ok
      end

      checkout_service = CheckoutService.new(
        account_id: account_id,
        shipping_address_id: decoded[:shipping_address_id],
        billing_address_id: decoded[:billing_address_id],
        notes: decoded[:notes],
        offer_code: decoded[:offer_code],
        payment_method: "online_payment",
        order_number: order_number
      )

      if checkout_service.call
        created_order = checkout_service.order
        created_order.update!(payment_status: "paid")
        PaymentLedgerService.record_success!(order: created_order, gateway: "cashfree", amount: paid_amount, gateway_response: verified, idempotency_key: "cf_return_#{created_order.order_number}")
        created_order.update_status!("confirmed", notes: "Online payment confirmed via Cashfree.", created_by: created_order.account)

        render json: {
          success: true,
          order_number: created_order.order_number,
          total_amount: created_order.total_amount,
          message: "Order placed and payment verified successfully"
        }, status: :ok
      else
        render json: { success: false, errors: checkout_service.errors.full_messages }, status: :unprocessable_entity
      end
    rescue JWT::DecodeError, JWT::ExpiredSignature
      render json: { success: false, errors: ["Payment verification token is invalid or expired"] }, status: :unauthorized
    end

    private

    def handle_cod_checkout
      checkout_service = CheckoutService.new(checkout_params.merge(account_id: current_user.id))

      if checkout_service.call
        order = Order.includes(order_relations).find(checkout_service.order.id)
        render json: {
          success: true,
          data: OrderSerializer.new(order).serializable_hash,
          message: "Order placed successfully"
        }, status: :created
      else
        render json: { success: false, errors: checkout_service.errors.full_messages }, status: :unprocessable_entity
      end
    end

    def handle_cashfree_checkout
      checkout_service = CheckoutService.new(
        checkout_params.merge(account_id: current_user.id, payment_method: "online_payment")
      )

      unless checkout_service.call
        return render json: { success: false, errors: checkout_service.errors.full_messages }, status: :unprocessable_entity
      end

      order = checkout_service.order
      if order.total_amount.to_d <= 0
        order.update!(payment_status: "paid")
        order.update_status!("confirmed", notes: "Zero balance order confirmed.", created_by: current_user)
        return render json: {
          success: true,
          data: OrderSerializer.new(order.reload).serializable_hash,
          message: "Order placed successfully"
        }, status: :created
      end

      session_data = build_cashfree_session(order)
      render json: {
        success: true,
        data: session_data,
        message: "Cashfree payment session created successfully"
      }, status: :ok
    rescue CashfreeService::Error => e
      order&.update_status!("cancelled", notes: "Payment gateway session failed: #{e.message}", created_by: current_user) if order&.can_be_cancelled?
      render json: { success: false, errors: [e.message] }, status: :unprocessable_entity
    end

    def build_cashfree_session(order)
      payload = {
        purpose: "cashfree_checkout",
        account_id: order.account_id,
        expected_total_amount: order.total_amount.to_f.round(2),
        temp_order_number: order.order_number
      }

      token = JwtToken.encode(payload, 24.hours.from_now)
      service = CashfreeService.new
      frontend_base = ENV.fetch("FRONTEND_SUCCESS_URL", "http://localhost:3001").chomp("/")
      return_url = "#{frontend_base}/payment-success?order_id=#{order.order_number}&token=#{CGI.escape(token)}"

      data = service.get_or_create_order(order: order, return_url: return_url)
      {
        order_id: data["order_id"] || order.order_number,
        payment_session_id: data["payment_session_id"],
        payment_link: data["payment_link"],
        order_number: order.order_number,
        token: token,
        amount: order.total_amount.to_f.round(2),
        redirect_url: return_url
      }
    end

    def order_relations
      [
        { account: :addresses },
        :shipping_address,
        :billing_address,
        { order_items: [:product, :variant] },
        { order_statuses: :created_by },
        :shiprocket_shipment,
        :shipment_tracking_events,
        :shipments,
        :order_activities,
        :refunds,
        :credit_notes,
        :return_requests,
        { proof_of_delivery_attachment: :blob }
      ]
    end

    def set_order
      identifier = params[:id].to_s
      scope = current_user.orders.includes(order_relations)
      @order = scope.find_by(order_number: identifier) || scope.find_by(id: identifier)
      render json: { success: false, errors: ["Order not found"] }, status: :not_found unless @order
    end

    def checkout_params
      params.permit(:shipping_address_id, :billing_address_id, :payment_method, :notes, :offer_code, :marketing_campaign_id)
    end
  end
end
