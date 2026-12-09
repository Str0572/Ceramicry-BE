require "csv"

ActiveAdmin.register_page "Shipping Reconciliation" do
  menu parent: "Payments & Finance", label: "Shipping & COD Reconciliation", priority: 7

  page_action :export_csv, method: :get do
    from_date = params[:from].present? ? Date.parse(params[:from]).beginning_of_day : 30.days.ago.beginning_of_day
    to_date = params[:to].present? ? Date.parse(params[:to]).end_of_day : Time.current.end_of_day
    shipments = ShiprocketShipment.includes(order: :cod_collection).where(created_at: from_date..to_date).order(created_at: :desc)

    csv_data = CSV.generate(headers: true) do |csv|
      csv << [
        "Order Number", "Date", "AWB", "Courier", "Payment Method", "Shipment Status",
        "Customer Shipping Charged", "Estimated Shiprocket Cost", "Actual Shiprocket Cost",
        "Cost Variance", "COD Expected", "COD Status", "Remitted Amount", "UTR"
      ]
      shipments.each do |s|
        o = s.order
        cod = o.cod_collection
        csv << [
          o.order_number,
          s.created_at.strftime("%Y-%m-%d"),
          s.awb_code,
          s.courier_name,
          o.payment_method,
          s.status,
          o.shipping_amount.to_f,
          s.estimated_shipping_cost&.to_f,
          s.actual_shipping_cost&.to_f,
          s.shipping_cost_variance&.to_f,
          cod&.expected_amount&.to_f,
          cod&.status,
          cod&.remitted_amount&.to_f,
          cod&.utr_number
        ]
      end
    end

    send_data csv_data, filename: "shiprocket-reconciliation-#{Date.current}.csv", type: "text/csv"
  end

  content title: "Shiprocket Billing, Shipping Cost & COD Remittance Reconciliation" do
    from_date = params[:from].present? ? (Date.parse(params[:from]).beginning_of_day rescue 30.days.ago.beginning_of_day) : 30.days.ago.beginning_of_day
    to_date = params[:to].present? ? (Date.parse(params[:to]).end_of_day rescue Time.current.end_of_day) : Time.current.end_of_day

    shipments = ShiprocketShipment.includes(order: :cod_collection).where(created_at: from_date..to_date).order(created_at: :desc)
    orders = shipments.map(&:order).uniq

    customer_charged = orders.sum { |o| o.shipping_amount.to_d }
    est_cost = shipments.sum { |s| s.estimated_shipping_cost.to_d }
    actual_cost = shipments.sum { |s| s.actual_shipping_cost.to_d }
    cod_count = orders.count(&:cash_on_delivery?)
    prepaid_count = orders.count(&:online_payment?)
    delivered_count = shipments.count { |s| s.status == "delivered" }
    rto_count = shipments.count { |s| s.status.to_s.start_with?("rto") }
    cancelled_count = shipments.count { |s| s.status == "cancelled" }

    cod_scope = CodCollection.where(created_at: from_date..to_date)
    cod_expected = cod_scope.sum(:expected_amount).to_d
    cod_remitted = cod_scope.where(status: "remitted").sum(:remitted_amount).to_d
    cod_pending = cod_scope.where(status: %w[pending collected]).sum(:expected_amount).to_d
    cod_disputed = cod_scope.where(status: "disputed").sum(:expected_amount).to_d

    div style: "background: #fff; padding: 14px 18px; border-radius: 8px; margin-bottom: 16px; border: 1px solid #e5e7eb; display: flex; justify-content: space-between; align-items: center; flex-wrap: wrap; gap: 12px;" do
      form action: admin_shipping_reconciliation_path, method: :get, style: "display: flex; gap: 10px; align-items: center; flex-wrap: wrap;" do
        label "From:"
        input type: "date", name: "from", value: from_date.to_date.iso8601
        label "To:"
        input type: "date", name: "to", value: to_date.to_date.iso8601
        input type: "submit", value: "Filter", style: "cursor: pointer;"
      end
      div do
        link_to "Export Reconciliation CSV",
                admin_shipping_reconciliation_export_csv_path(from: from_date.to_date.iso8601, to: to_date.to_date.iso8601),
                class: "button"
      end
    end

    columns do
      column do
        panel "Shipment Volume & Breakdown" do
          para "Total Shiprocket Shipments: #{shipments.size}"
          para "COD Shipments: #{cod_count} | Prepaid Shipments: #{prepaid_count}"
          para "Delivered: #{delivered_count} | RTO: #{rto_count} | Cancelled: #{cancelled_count}"
        end
      end
      column do
        panel "Shipping Charges vs Actual Courier Costs" do
          para "Customer Shipping Charged: ₹#{number_with_delimiter(customer_charged.round(2))}"
          para "Estimated Shiprocket Cost: ₹#{number_with_delimiter(est_cost.round(2))}"
          para "Actual Verified Shiprocket Cost: ₹#{number_with_delimiter(actual_cost.round(2))}"
          para "Net Difference (Charged - Actual): ₹#{number_with_delimiter((customer_charged - actual_cost).round(2))}"
        end
      end
      column do
        panel "Shiprocket COD Remittance Summary" do
          para "Total COD Expected: ₹#{number_with_delimiter(cod_expected.round(2))}"
          para "Pending Remittance: ₹#{number_with_delimiter(cod_pending.round(2))}"
          para "Settled / Remitted: ₹#{number_with_delimiter(cod_remitted.round(2))}"
          para "Disputed COD: ₹#{number_with_delimiter(cod_disputed.round(2))}"
        end
      end
    end

    panel "Order-Wise Shipment & COD Reconciliation" do
      table_for shipments do
        column("Order") { |s| link_to s.order.order_number, admin_order_path(s.order) }
        column("AWB") { |s| link_to(s.awb_code || "Pending", admin_shiprocket_shipment_path(s)) }
        column :courier_name
        column("Payment") { |s| s.order.payment_method&.humanize }
        column :status do |s|
          status_tag(s.status || "created")
        end
        column("Customer Charged") { |s| "₹#{s.order.shipping_amount}" }
        column("Estimated Cost") { |s| s.estimated_shipping_cost ? "₹#{s.estimated_shipping_cost}" : "-" }
        column("Actual Cost") { |s| s.actual_shipping_cost ? "₹#{s.actual_shipping_cost}" : "-" }
        column("Cost Diff") { |s| s.shipping_cost_variance ? "₹#{s.shipping_cost_variance}" : "-" }
        column("COD Status") { |s| s.order.cod_collection ? status_tag(s.order.cod_collection.status) : "-" }
        column("COD Remitted") { |s| s.order.cod_collection ? "₹#{s.order.cod_collection.remitted_amount}" : "-" }
        column("UTR") { |s| s.order.cod_collection&.utr_number || "-" }
      end
    end
  end
end
