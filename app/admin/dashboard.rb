ActiveAdmin.register_page "Dashboard" do
  menu priority: 1, label: proc { I18n.t("active_admin.dashboard") }

  page_action :export_sales_csv, method: :get do
    from_date = params[:from].present? ? Date.parse(params[:from]).beginning_of_day : 30.days.ago.beginning_of_day
    to_date = params[:to].present? ? Date.parse(params[:to]).end_of_day : Time.current.end_of_day
    orders = Order.includes(:account).where(created_at: from_date..to_date).order(created_at: :desc)

    csv_data = CSV.generate(headers: true) do |csv|
      csv << [ "Order Number", "Invoice Number", "Date", "Customer", "Status", "Payment Method", "Payment Status", "Subtotal", "Discount", "CGST", "SGST", "IGST", "Shipping", "Total" ]
      orders.each do |o|
        csv << [
          o.order_number,
          o.invoice_number,
          o.created_at.strftime("%Y-%m-%d %H:%M"),
          o.account&.full_name,
          o.status,
          o.payment_method,
          o.payment_status,
          o.subtotal.to_f,
          (o.discount_amount.to_d + o.automatic_discount_amount.to_d).to_f,
          o.cgst_amount.to_f,
          o.sgst_amount.to_f,
          o.igst_amount.to_f,
          o.shipping_amount.to_f,
          o.total_amount.to_f
        ]
      end
    end

    send_data csv_data, filename: "ceramicry-sales-#{Date.current}.csv", type: "text/csv"
  end

  content title: "Ceramicry Seller Command Center" do
    from_date = params[:from].present? ? (Date.parse(params[:from]).beginning_of_day rescue 30.days.ago.beginning_of_day) : 30.days.ago.beginning_of_day
    to_date = params[:to].present? ? (Date.parse(params[:to]).end_of_day rescue Time.current.end_of_day) : Time.current.end_of_day

    div class: "cr-dash-toolbar" do
      form action: admin_dashboard_path, method: :get, class: "cr-date-form" do
        div class: "cr-field" do
          label "From Date", for: "dash_from"
          input id: "dash_from", type: "date", name: "from", value: from_date.to_date.iso8601
        end
        div class: "cr-field" do
          label "To Date", for: "dash_to"
          input id: "dash_to", type: "date", name: "to", value: to_date.to_date.iso8601
        end
        div class: "cr-toolbar-actions" do
          input type: "submit", value: "Apply Date Range"
          a "Reset", href: admin_dashboard_path, class: "button"
        end
      end
      div do
        link_to "Export Sales CSV",
                admin_dashboard_export_sales_csv_path(from: from_date.to_date.iso8601, to: to_date.to_date.iso8601),
                class: "button"
      end
    end

    scoped_orders = Order.where(created_at: from_date..to_date)
    non_cancelled = scoped_orders.where.not(status: %w[cancelled payment_failed])
    revenue_orders = scoped_orders.where(status: %w[confirmed processing packed ready_to_ship shipped in_transit out_for_delivery delivered])

    gross_sales = non_cancelled.sum(:subtotal).to_d
    discounts_total = non_cancelled.sum("discount_amount + automatic_discount_amount").to_d
    refunds_total = Refund.where(created_at: from_date..to_date, status: %w[initiated completed]).sum(:amount).to_d
    shipping_revenue = non_cancelled.sum(:shipping_amount).to_d
    shipping_expenses = non_cancelled.sum("COALESCE(shipping_cost_actual, 0)").to_d
    gateway_fees = PaymentTransaction.where(created_at: from_date..to_date, status: %w[successful partially_refunded refunded]).sum(:gateway_fee).to_d
    net_sales = [ gross_sales - discounts_total - refunds_total, 0.to_d ].max
    total_revenue = revenue_orders.sum(:total_amount).to_d
    total_orders = scoped_orders.count
    avg_order_value = revenue_orders.any? ? (total_revenue / revenue_orders.count) : 0.to_d

    items_in_range = OrderItem.joins(:order).where(orders: { id: revenue_orders.select(:id) })
    items_with_cost = items_in_range.where.not(unit_cost: nil)
    cogs_complete = items_in_range.count == items_with_cost.count && items_in_range.any?
    estimated_cogs = items_with_cost.sum("quantity * unit_cost").to_d
    gross_profit = net_sales - estimated_cogs
    net_profit_estimate = gross_profit + shipping_revenue - shipping_expenses - gateway_fees

    status_counts = scoped_orders.group(:status).count
    failed_payments_count = PaymentTransaction.where(created_at: from_date..to_date, status: "failed").count
    cod_pending_total = CodCollection.where(status: "pending").sum(:expected_amount).to_d
    return_requests_open = ReturnRequest.where(status: %w[requested approved received]).count
    refunds_pending_count = Refund.where(status: %w[pending initiated]).count

    total_customers = Account.where(deleted_at: nil, anonymized_at: nil).count
    new_customers = Account.where(deleted_at: nil, created_at: from_date..to_date).count
    repeat_customers = Order.where.not(status: "cancelled").group(:account_id).having("COUNT(*) > 1").count.size

    panel "Sales & Financial Overview (#{from_date.to_date} to #{to_date.to_date})" do
      div class: "cr-kpi-grid" do
        div class: "cr-kpi-card cr-accent-green" do
          para "Total Revenue", class: "cr-kpi-label"
          para "₹#{number_with_delimiter(total_revenue.round(0))}", class: "cr-kpi-value"
          para "#{revenue_orders.count} active/completed orders | AOV: ₹#{number_with_delimiter(avg_order_value.round(0))}", class: "cr-kpi-meta"
        end
        div class: "cr-kpi-card cr-accent-blue" do
          para "Gross / Net Sales", class: "cr-kpi-label"
          para "₹#{number_with_delimiter(gross_sales.round(0))} / ₹#{number_with_delimiter(net_sales.round(0))}", class: "cr-kpi-value"
          para "Discounts: ₹#{number_with_delimiter(discounts_total.round(0))} | Refunds: ₹#{number_with_delimiter(refunds_total.round(0))}", class: "cr-kpi-meta"
        end
        div class: "cr-kpi-card cr-accent-amber" do
          para "Profit Estimate #{cogs_complete ? '' : '(Partial COGS)'}", class: "cr-kpi-label"
          para "₹#{number_with_delimiter(net_profit_estimate.round(0))}", class: "cr-kpi-value"
          para "COGS: ₹#{number_with_delimiter(estimated_cogs.round(0))} | GW: ₹#{number_with_delimiter(gateway_fees.round(0))} | Ship: ₹#{number_with_delimiter(shipping_expenses.round(0))}", class: "cr-kpi-meta"
        end
        div class: "cr-kpi-card cr-accent-espresso" do
          para "Customers", class: "cr-kpi-label"
          para total_customers.to_s, class: "cr-kpi-value"
          para "New (period): #{new_customers} | Repeat buyers: #{repeat_customers}", class: "cr-kpi-meta"
        end
      end

      unless cogs_complete
        div class: "cr-alert-banner" do
          text_node "Note: Some sold SKUs do not have a Cost Price configured on Variants. Profit figures remain partial estimates until Variant Cost Prices are populated."
        end
      end
    end

    panel "Operations & Exception Queues" do
      div class: "cr-kpi-grid" do
        div class: "cr-kpi-card cr-accent-espresso" do
          para "Total Orders", class: "cr-kpi-label"
          para total_orders.to_s, class: "cr-kpi-value"
          para "Pending: #{status_counts['pending'].to_i + status_counts['pending_payment'].to_i} | Processing: #{status_counts['confirmed'].to_i + status_counts['processing'].to_i + status_counts['packed'].to_i}", class: "cr-kpi-meta"
        end
        div class: "cr-kpi-card cr-accent-blue" do
          para "Fulfillment", class: "cr-kpi-label"
          para (status_counts["shipped"].to_i + status_counts["in_transit"].to_i + status_counts["out_for_delivery"].to_i).to_s, class: "cr-kpi-value"
          para "Delivered: #{status_counts['delivered'].to_i} | Cancelled: #{status_counts['cancelled'].to_i}", class: "cr-kpi-meta"
        end
        div class: "cr-kpi-card cr-accent-amber" do
          para "Returns & Refunds", class: "cr-kpi-label"
          para "#{return_requests_open} open", class: "cr-kpi-value"
          para "Pending/Initiated Refunds: #{refunds_pending_count}", class: "cr-kpi-meta"
        end
        div class: "cr-kpi-card cr-accent-red" do
          para "Payments & COD", class: "cr-kpi-label"
          para "₹#{number_with_delimiter(cod_pending_total.round(0))}", class: "cr-kpi-value"
          para "COD pending | Failed payments (period): #{failed_payments_count}", class: "cr-kpi-meta"
        end
      end
    end

    sr_scope = ShiprocketShipment.where(created_at: from_date..to_date)
    sr_counts = sr_scope.group(:status).count
    sr_pending_awb = sr_scope.where(awb_code: [ nil, "" ]).count
    sr_pickup_pending = sr_scope.where.not(awb_code: [ nil, "" ]).where(pickup_status: [ nil, "failed" ]).count
    sr_est_cost = sr_scope.sum("COALESCE(estimated_shipping_cost, 0)").to_d
    sr_actual_cost = sr_scope.sum("COALESCE(actual_shipping_cost, 0)").to_d

    panel "Shiprocket Fulfillment & Remittance Overview" do
      div class: "cr-kpi-grid" do
        div class: "cr-kpi-card" do
          para "Total Shipments", class: "cr-kpi-label"
          para sr_scope.count.to_s, class: "cr-kpi-value"
          para "Pending AWB: #{sr_pending_awb} | Pickup Pending: #{sr_pickup_pending}", class: "cr-kpi-meta"
        end
        div class: "cr-kpi-card cr-accent-blue" do
          para "In Transit & OFD", class: "cr-kpi-label"
          para (sr_counts["picked_up"].to_i + sr_counts["shipped"].to_i + sr_counts["in_transit"].to_i + sr_counts["reached_destination_hub"].to_i + sr_counts["out_for_delivery"].to_i).to_s, class: "cr-kpi-value"
          para "In Transit: #{sr_counts['in_transit'].to_i + sr_counts['reached_destination_hub'].to_i} | OFD: #{sr_counts['out_for_delivery'].to_i}", class: "cr-kpi-meta"
        end
        div class: "cr-kpi-card cr-accent-green" do
          para "Delivered & Exceptions", class: "cr-kpi-label"
          para sr_counts["delivered"].to_i.to_s, class: "cr-kpi-value"
          para "Failed: #{sr_counts['delivery_failed'].to_i} | NDR: #{sr_counts['ndr_pending'].to_i} | Cancelled: #{sr_counts['cancelled'].to_i}", class: "cr-kpi-meta"
        end
        div class: "cr-kpi-card cr-accent-amber" do
          para "RTO & Shipping Cost", class: "cr-kpi-label"
          para "#{sr_counts['rto_initiated'].to_i + sr_counts['rto_in_transit'].to_i} / #{sr_counts['rto_delivered'].to_i}", class: "cr-kpi-value"
          para "Est: ₹#{number_with_delimiter(sr_est_cost.round(0))} | Actual: ₹#{number_with_delimiter(sr_actual_cost.round(0))}", class: "cr-kpi-meta"
        end
      end

      div class: "cr-quick-actions" do
        span link_to("Manage Shiprocket Shipments", admin_shiprocket_shipments_path, class: "button")
        span link_to("NDR Management", admin_ndr_records_path, class: "button")
        span link_to("RTO Inspections", admin_rto_inspections_path, class: "button")
        span link_to("Shipping & COD Reconciliation", admin_shipping_reconciliation_path, class: "button")
      end
    end

    stock_stats = Variant.active.pick(
      Arel.sql("COUNT(*)"),
      Arel.sql("COALESCE(SUM(stock_quantity), 0)"),
      Arel.sql("COALESCE(SUM(reserved_quantity), 0)"),
      Arel.sql("COUNT(*) FILTER (WHERE stock_quantity - reserved_quantity > 0 AND stock_quantity - reserved_quantity <= low_stock_threshold)"),
      Arel.sql("COUNT(*) FILTER (WHERE stock_quantity - reserved_quantity <= 0)")
    )

    panel "Inventory Health" do
      div class: "cr-kpi-grid cr-kpi-grid--5" do
        div class: "cr-kpi-card cr-accent-espresso" do
          para "Active SKUs", class: "cr-kpi-label"
          para stock_stats[0].to_i.to_s, class: "cr-kpi-value"
        end
        div class: "cr-kpi-card cr-accent-green" do
          para "Physical Units", class: "cr-kpi-label"
          para number_with_delimiter(stock_stats[1].to_i), class: "cr-kpi-value"
        end
        div class: "cr-kpi-card cr-accent-blue" do
          para "Reserved Units", class: "cr-kpi-label"
          para number_with_delimiter(stock_stats[2].to_i), class: "cr-kpi-value"
        end
        div class: "cr-kpi-card cr-accent-amber" do
          para "Low Stock", class: "cr-kpi-label"
          para stock_stats[3].to_i.to_s, class: "cr-kpi-value"
        end
        div class: "cr-kpi-card cr-accent-red" do
          para "Out of Stock", class: "cr-kpi-label"
          para stock_stats[4].to_i.to_s, class: "cr-kpi-value"
        end
      end

      low_stock_variants = Variant.active
                                  .where("stock_quantity - reserved_quantity <= low_stock_threshold")
                                  .includes(:product)
                                  .order(Arel.sql("stock_quantity - reserved_quantity ASC"))
                                  .limit(10)

      if low_stock_variants.any?
        div style: "margin-top: 18px;" do
          table_for low_stock_variants do
            column("Product") { |v| v.product ? link_to(v.product.name, admin_product_path(v.product)) : "-" }
            column("SKU") { |v| link_to(v.sku, admin_variant_path(v)) }
            column("Physical", &:stock_quantity)
            column("Reserved", &:reserved_quantity)
            column("Available") do |v|
              avail = v.available_quantity
              color = avail.zero? ? "#b91c1c" : "#b45309"
              span avail, style: "font-weight: 700; color: #{color};"
            end
          end
        end
      end
    end

    div class: "cr-two-col" do
      panel "Sales Trend (Selected Period)" do
        daily_revenue = revenue_orders.group_by_day(:created_at, range: from_date..to_date, format: "%b %d").sum(:total_amount)
        line_chart daily_revenue, height: "260px", colors: [ "#1976d2" ], xtitle: "Date", ytitle: "Revenue (₹)"
      end

      panel "Orders by Status" do
        pie_chart scoped_orders.group(:status).count, height: "260px"
      end
    end

    div class: "cr-two-col" do
      panel "Top Selling Products" do
        top_products = Product.joins(order_items: :order)
                              .where(orders: { id: revenue_orders.select(:id) })
                              .group("products.id, products.name, products.slug")
                              .select("products.id, products.name, products.slug, SUM(order_items.quantity - order_items.cancelled_quantity) as total_quantity, SUM(order_items.total_price) as total_sales")
                              .order("total_quantity DESC")
                              .limit(10)

        table_for top_products do
          column("Product") { |p| link_to p.name, admin_product_path(p) }
          column("Units Sold", &:total_quantity)
          column("Revenue") { |p| "₹#{number_with_delimiter(p.total_sales.to_i)}" }
        end
      end

      panel "Top Customers (Lifetime Value)" do
        top_customers = Account.joins(:orders)
                               .where(orders: { status: %w[confirmed processing packed ready_to_ship shipped in_transit out_for_delivery delivered] })
                               .group("accounts.id, accounts.full_name, accounts.email")
                               .select("accounts.id, accounts.full_name, accounts.email, COUNT(orders.id) as orders_count, SUM(orders.total_amount) as ltv")
                               .order("ltv DESC")
                               .limit(10)

        table_for top_customers do
          column("Customer") { |a| link_to a.full_name, admin_account_path(a) }
          column("Orders", &:orders_count)
          column("Lifetime Value") { |a| "₹#{number_with_delimiter(a.ltv.to_i)}" }
        end
      end
    end
  end
end
