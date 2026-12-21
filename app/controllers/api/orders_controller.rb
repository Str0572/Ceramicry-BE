module Api
  class OrdersController < ApplicationController
    skip_before_action :authenticate_request, only: [ :cashfree_return ]
    before_action :set_order, only: [ :show, :cancel, :cancel_items, :request_return, :track, :add_notes, :retry_payment, :reorder, :invoice ]

    UNPAID_ONLINE_STATUSES = %w[pending pending_payment payment_failed].freeze

    STATUS_GROUPS = {
      "active" => %w[pending pending_payment confirmed processing packed ready_to_ship shipped in_transit out_for_delivery delivery_failed ndr_pending],
      "delivered" => %w[delivered],
      "returns" => %w[return_requested return_approved return_rejected returned refund_pending refunded rto_initiated rto_in_transit rto_delivered],
      "cancelled" => %w[cancelled payment_failed]
    }.freeze

    def index
      orders = current_user.orders
      if (group = STATUS_GROUPS[params[:status_group].to_s])
        orders = orders.where(status: group & Order.statuses.keys)
      end
      orders = orders.where(payment_method: "online_payment", status: UNPAID_ONLINE_STATUSES, payment_status: %w[pending failed]) if params[:awaiting_payment].present?
      orders = orders
                           .includes(:shipping_address, :shiprocket_shipment, :inventory_reservations,
                                     order_items: [ { variant: { product_images_attachments: :blob } }, :product ])
                           .recent
                           .page(params[:page])
                           .per(per_page_param(10, 50))

      render_success(
        ActiveModelSerializers::SerializableResource.new(orders, each_serializer: OrderListSerializer).as_json,
        meta: pagination_meta(orders)
      )
    end

    def show
      render_success(OrderSerializer.new(@order))
    end

    def checkout
      unless %w[cash_on_delivery online_payment].include?(params[:payment_method].to_s)
        return render_error("Invalid payment method. Only COD and Online Payment are supported.", code: "invalid_payment_method", field: "payment_method")
      end
      return render_error("Shipping and billing addresses are required", code: "address_required") unless params[:shipping_address_id].present? && params[:billing_address_id].present?

      if params[:payment_method] == "cash_on_delivery" && cod_code_required?
        return render_error("Please verify your order with the OTP we emailed you.", code: "cod_verification_required", field: "cod_code")
      end

      if params[:payment_method] == "online_payment" && (reusable = reusable_pending_order)
        return render_online_session(reusable, status: :ok)
      end

      service = CheckoutService.new(checkout_params.merge(account_id: current_user.id, idempotency_key: idempotency_key))
      order = service.call
      return render_error(service.errors.full_messages, code: service.error_code || "checkout_failed") unless order

      CodVerificationService.consume!(current_user) if order.cash_on_delivery? && !service.replayed?

      if order.online_payment?
        cancel_superseded_unpaid_orders!(except: order) unless service.replayed?
        return render_online_session(order, status: service.replayed? ? :ok : :created) if order.total_amount.positive?

        confirm_zero_value_order!(order)
      end

      render_success({ order: OrderSerializer.new(order.reload).as_json, payment: nil },
                     message: "Order placed successfully", status: service.replayed? ? :ok : :created)
    rescue CashfreeService::Error => e
      order&.update_status!("cancelled", notes: "Payment gateway session failed: #{e.message}", created_by: current_user) if order&.can_be_cancelled?
      render_error(customer_gateway_message(e), code: "payment_gateway_error")
    end

    # Step 1 of a cash-on-delivery order: email a confirmation code.
    def send_cod_code
      return render_error("Please add an email address to your account first.", code: "email_required") if current_user.email.blank?

      case CodVerificationService.send_code!(current_user)
      when :too_soon
        render_error("An OTP was sent a moment ago. Please wait a minute before requesting another.", code: "cod_code_too_soon", status: :too_many_requests)
      else
        render_success({ sent_to: mask_email(current_user.email), expires_in_minutes: 10 }, message: "We emailed you a verification OTP")
      end
    end

    # Step 2: check the code. The order itself is placed by the normal checkout call afterwards.
    def verify_cod_code
      case CodVerificationService.verify!(current_user, params[:code])
      when :verified
        render_success({ verified: true }, message: "OTP verified")
      when :locked
        render_error("Too many incorrect attempts. Please request a new OTP.", code: "cod_code_locked", status: :too_many_requests)
      when :expired
        render_error("This OTP has expired. Please request a new one.", code: "cod_code_expired")
      else
        render_error("That OTP is not correct. Please check your email and try again.", code: "cod_code_invalid", field: "code")
      end
    end

    def order_review
      return render_error("Shipping and billing addresses are required", code: "address_required") unless params[:shipping_address_id].present? && params[:billing_address_id].present?

      service = CheckoutService.new(checkout_params.merge(account_id: current_user.id, payment_method: params[:payment_method].presence || "cash_on_delivery"))
      summary = service.preview_summary
      return render_error(service.errors.full_messages, code: service.error_code || "review_failed") unless summary

      render_success(summary.merge(items: summary[:items].map { |i| CartItemSerializer.new(i).as_json }))
    end

    def retry_payment
      unless @order.online_payment? && @order.status.in?(UNPAID_ONLINE_STATUSES) && @order.payment_status.in?(%w[payment_pending failed])
        return render_error("This order is not eligible for payment retry", code: "retry_not_allowed")
      end

      unless @order.reclaim_offer_usage!
        return render_error("The coupon on this order has already been used, so this payment cannot be retried. Please place a new order.",
                            code: "coupon_already_used")
      end

      ensure_reservation!(@order)
      @order.update!(payment_status: "pending") if @order.failed?
      @order.update_status!("pending_payment", notes: "Customer retried payment", created_by: current_user) if @order.status == "payment_failed"
      render_online_session(@order.reload, status: :ok)
    rescue InventoryReservationService::InsufficientStockError => e
      render_error(e.message, code: "insufficient_stock")
    rescue CashfreeService::Error => e
      render_error(customer_gateway_message(e), code: "payment_gateway_error")
    end

    def reorder
      result = ReorderService.reorder(account: current_user, order: @order, order_item_ids: params[:order_item_ids].presence)
      if result[:added_items].any?
        render_success(result, message: "Items added to cart at current prices")
      else
        render_error("No eligible items available to reorder", code: "nothing_to_reorder")
      end
    end

    # The tax invoice exists only once goods are dispatched (GST time of supply).
    def invoice
      unless @order.invoice_available?
        return render_error("Your tax invoice will be available once the order is shipped.", status: :not_found, code: "invoice_not_ready")
      end

      send_data InvoicePdfService.generate_invoice_pdf(@order),
                filename: "invoice-#{@order.order_number}.pdf", type: "application/pdf", disposition: "attachment"
    end

    def cancel
      return render_error("Order cannot be cancelled at this stage", code: "cancel_not_allowed") unless @order.can_be_cancelled?

      if @order.update_status!("cancelled", notes: params[:notes].presence || "Cancelled by customer", created_by: current_user)
        message = @order.refund_due_on_cancel? ? "Order cancelled. Your refund has been initiated." : "Order cancelled successfully"
        render_success(OrderSerializer.new(@order.reload), message: message)
      else
        render_error("Order cannot be cancelled at this stage", code: "cancel_not_allowed")
      end
    end

    def cancel_items
      items = Array(params[:items]).map { |entry| { order_item_id: entry[:order_item_id], quantity: entry[:quantity] } }
      return render_error("Please select at least one item to cancel", code: "items_required") if items.empty?

      OrderModificationService.cancel_items!(order: @order, item_cancellations: items, actor: current_user,
                                             reason: params[:reason].presence || "Customer cancelled items")
      render_success(OrderSerializer.new(@order.reload), message: "Selected items cancelled successfully")
    rescue OrderModificationService::ModificationError, RefundService::RefundError => e
      render_error(e.message, code: "cancel_failed")
    end

    # Customers can only REQUEST a return. The order becomes "returned" when the
    # warehouse marks the package as received in the admin panel.
    def request_return
      return render_error("Order cannot be returned. Return window expired or not delivered yet.", code: "return_not_allowed") unless @order.can_be_returned?
      return render_error("Please tell us why you are returning this order", code: "reason_required", field: "reason") if params[:reason].to_s.strip.length < 3

      req = ReturnProcessingService.create_request!(
        order: @order,
        account: current_user,
        reason: params[:reason],
        comments: params[:notes].presence || params[:comments],
        items_params: Array(params[:items]).map { |i| { order_item_id: i[:order_item_id], quantity: i[:quantity], condition: i[:condition] } },
        images: params[:images]
      )
      render_success(
        { order: OrderSerializer.new(@order.reload).as_json, return_request: ReturnRequestSerializer.new(req).as_json },
        message: "Return request #{req.return_number} submitted. We will review it shortly."
      )
    rescue ReturnProcessingService::ReturnError => e
      render_error(e.message, code: "return_failed")
    end

    def track
      render_success(OrderTrackingPresenter.new(@order).as_json)
    end

    def add_notes
      return render_error("Notes cannot be blank", code: "notes_required", field: "notes") if params[:notes].blank?
      return render_error("Notes must be 500 characters or fewer", code: "notes_too_long", field: "notes") if params[:notes].to_s.length > 500

      @order.add_status_notes(params[:notes].to_s, created_by: current_user)
      render_success(OrderSerializer.new(@order.reload), message: "Notes added successfully")
    end

    def status_options
      render_success(
        order_statuses: Order.statuses.keys.map { |s| { value: s, label: s.humanize } },
        payment_statuses: Order.payment_statuses.keys.map { |s| { value: s, label: s.humanize } },
        payment_methods: Order.payment_methods.keys.map { |m| { value: m, label: m.humanize } }
      )
    end

    # Browser lands here after the Cashfree page. The signed checkout token proves which
    # order the browser started; the gateway is always asked for the real status.
    def cashfree_return
      order_number = params[:order_id].to_s.strip
      token = params[:token].to_s
      return render_error("Missing payment verification parameters", status: :bad_request, code: "bad_request") if order_number.blank? || token.blank?

      decoded = JwtToken.decode(token).symbolize_keys
      unless decoded[:purpose] == "cashfree_checkout" && decoded[:temp_order_number] == order_number
        return render_error("Invalid payment session token", status: :unauthorized, code: "invalid_token")
      end

      order = Order.find_by(order_number: order_number, account_id: decoded[:account_id])
      return render_error("Order not found", status: :not_found, code: "not_found") unless order

      verified = CashfreeService.new.verify_payment(order_number)
      gateway_status = verified.is_a?(Hash) ? verified["order_status"].to_s.upcase : ""

      if gateway_status == "PAID"
        result = PaymentConfirmationService.confirm!(
          order: order, amount: verified["order_amount"], gateway_payment_id: verified["cf_order_id"],
          gateway_response: verified, idempotency_key: "cf_return_#{order.order_number}", source: "return"
        )
        return render_error(result.message, code: "amount_mismatch") if result.status == :amount_mismatch

        return render_success(
          { order_number: order.order_number, total_amount: order.total_amount.to_f, status: result.status.to_s, paid: true },
          message: result.message
        )
      end

      if gateway_status == "ACTIVE"
        return render_success({ order_number: order.order_number, status: "pending", paid: false },
                              message: "Your payment is still being processed. We will update the order as soon as it is confirmed.")
      end

      render_error("Payment was not completed", status: :payment_required, code: "payment_not_completed")
    rescue JWT::DecodeError, JWT::ExpiredSignature
      render_error("Payment verification token is invalid or expired", status: :unauthorized, code: "invalid_token")
    end

    private

    # The payment gateway's own wording can contain account or configuration details, so customers only
    # see messages that help them fix their own input; everything else is logged and shown as a generic line.
    def customer_gateway_message(error)
      Rails.logger.error("[Payment gateway] #{error.message}")
      return error.message if error.message.to_s.start_with?("A valid 10-digit phone number")

      "We could not start the payment right now. Please try again in a moment."
    end

    # A repeated request for an order that already exists must not ask for a new code.
    def cod_code_required?
      return false if idempotency_key.present? && current_user.orders.exists?(checkout_idempotency_key: idempotency_key)

      !CodVerificationService.verified?(current_user)
    end

    def mask_email(email)
      local, domain = email.to_s.split("@", 2)
      "#{local.to_s.first(2)}***@#{domain}"
    end

    def idempotency_key
      (request.headers["Idempotency-Key"].presence || params[:idempotency_key].presence)&.to_s&.first(100)
    end

    # Same cart, same addresses, same coupon and still unpaid: continue that order instead of creating another.
    def reusable_pending_order
      signature = CheckoutService.cart_signature(account: current_user, shipping_address_id: params[:shipping_address_id],
                                                 billing_address_id: params[:billing_address_id],
                                                 offer_code: params[:offer_code].presence || current_user.cart&.offer_code)
      order = current_user.orders.online_payment
                          .where(status: UNPAID_ONLINE_STATUSES, payment_status: %w[pending failed], cart_signature: signature)
                          .where("created_at > ?", 12.hours.ago).order(created_at: :desc).first
      return nil unless order

      ensure_reservation!(order)
      order.update!(payment_status: "pending") if order.failed?
      order.update_status!("pending_payment", notes: "Customer resumed checkout", created_by: current_user) if order.status == "payment_failed"
      order
    rescue InventoryReservationService::InsufficientStockError
      order&.update_status!("cancelled", notes: "Stock no longer available when checkout resumed", created_by: current_user)
      nil
    end

    def cancel_superseded_unpaid_orders!(except:)
      current_user.orders.online_payment
                  .where(status: UNPAID_ONLINE_STATUSES, payment_status: %w[pending failed])
                  .where.not(id: except.id).find_each do |stale|
        stale.update_status!("cancelled", notes: "Replaced by a newer checkout", created_by: current_user)
      end
    end

    def ensure_reservation!(order)
      return if order.inventory_reservations.active_unexpired.exists?
      return if StockMovement.exists?(order_id: order.id, movement_type: "order_deduction")

      InventoryReservationService.release_for_order!(order: order, status: "expired")
      InventoryReservationService.reserve_for_order!(account: current_user, order: order, items: order.order_items.includes(:product, :variant))
    end

    def confirm_zero_value_order!(order)
      order.update!(payment_status: "paid")
      order.update_status!("confirmed", notes: "Zero balance order confirmed.", created_by: current_user)
      PaymentConfirmationService.remove_ordered_items_from_cart!(order)
    end

    def render_online_session(order, status:)
      render_success(
        { order: OrderSerializer.new(order).as_json, payment: build_cashfree_session(order) },
        message: "Payment session ready",
        status: status
      )
    end

    def build_cashfree_session(order)
      token = JwtToken.encode(
        { purpose: "cashfree_checkout", account_id: order.account_id, temp_order_number: order.order_number },
        24.hours.from_now
      )
      frontend_base = ENV.fetch("FRONTEND_SUCCESS_URL", "http://localhost:3001").chomp("/")
      return_url = "#{frontend_base}/payment-success?order_id=#{order.order_number}&token=#{CGI.escape(token)}"

      data = CashfreeService.new.get_or_create_order(order: order, return_url: return_url)
      {
        order_number: order.order_number,
        payment_session_id: data["payment_session_id"],
        token: token,
        amount: order.total_amount.to_f.round(2),
        reservation_expires_at: order.reservation_expires_at
      }
    end

    def set_order
      @order = current_user.orders.includes(order_relations).find_by(order_number: params[:order_number].to_s)
      render_error("Order not found", status: :not_found, code: "not_found") unless @order
    end

    def order_relations
      [
        :shipping_address, :billing_address, :shiprocket_shipment, :shipments, :refunds, :credit_notes,
        :return_requests, :inventory_reservations,
        { order_items: [ :product, { variant: { product_images_attachments: :blob } } ] },
        { order_statuses: :created_by },
        { proof_of_delivery_attachment: :blob }
      ]
    end

    def checkout_params
      params.permit(:shipping_address_id, :billing_address_id, :payment_method, :notes, :offer_code, :marketing_campaign_id).to_h.symbolize_keys
    end
  end
end
