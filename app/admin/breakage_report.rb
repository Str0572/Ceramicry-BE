require "csv"

# Damage claims: which products and which couriers lead to broken or defective deliveries.
ActiveAdmin.register_page "Breakage Report" do
  menu parent: "Orders & Fulfillment", label: "Breakage Report", priority: 6

  controller do
    def period
      from = (Date.parse(params[:from]) rescue 90.days.ago.to_date)
      to = (Date.parse(params[:to]) rescue Date.current)
      [ from.beginning_of_day, to.end_of_day ]
    end

    # One row per product: units sold in delivered orders vs units claimed as damaged or defective.
    def rows(from, to)
      claimed = ReturnItem.joins(:return_request, order_item: :product)
                          .where(condition: %w[damaged defective], return_requests: { created_at: from..to })
                          .group("products.id", "products.name", "products.sku").sum(:quantity)
      sold = OrderItem.joins(:order)
                      .where(orders: { status: %w[delivered return_requested return_approved returned refund_pending refunded], created_at: from..to })
                      .group(:product_id).sum(:quantity)
      claimed.map do |(product_id, name, sku), units|
        total = sold[product_id].to_i
        { name: name, sku: sku, claimed: units, sold: total, rate: total.positive? ? (units * 100.0 / total).round(1) : nil }
      end.sort_by { |r| -r[:claimed] }
    end

    def by_courier(from, to)
      ReturnRequest.joins(order: :shiprocket_shipment)
                   .joins("INNER JOIN return_items ON return_items.return_request_id = return_requests.id")
                   .where(return_items: { condition: %w[damaged defective] }, return_requests: { created_at: from..to })
                   .group("shiprocket_shipments.courier_name").distinct.count("return_requests.id")
    end
  end

  page_action :export_csv, method: :get do
    from, to = period
    data = ReportCsv.generate do |csv|
      csv << [ "Product", "SKU", "Damaged or defective units", "Units sold (delivered orders)", "Breakage rate %" ]
      rows(from, to).each { |r| csv << [ r[:name], r[:sku], r[:claimed], r[:sold], r[:rate] ] }
    end
    send_data data, filename: "breakage-report-#{Date.current}.csv", type: "text/csv"
  end

  content title: "Breakage Report" do
    from, to = controller.period
    data = controller.rows(from, to)
    couriers = controller.by_courier(from, to)

    form method: :get do
      label "From "
      input type: "date", name: "from", value: from.to_date
      label " To "
      input type: "date", name: "to", value: to.to_date
      input type: "submit", value: "Show"
      text_node " "
      a "Download CSV", href: admin_breakage_report_export_csv_path(from: from.to_date, to: to.to_date)
    end

    panel "Products with damage or defect claims" do
      if data.empty?
        para "No damage or defect claims in this period."
      else
        table_for data do
          column("Product") { |r| r[:name] }
          column("SKU") { |r| r[:sku] }
          column("Claimed units") { |r| r[:claimed] }
          column("Units sold") { |r| r[:sold] }
          column("Breakage rate") { |r| r[:rate] ? "#{r[:rate]}%" : "-" }
        end
      end
    end

    panel "Damage claims by courier" do
      if couriers.empty?
        para "No claims linked to a courier in this period."
      else
        table_for couriers.sort_by { |_, n| -n } do
          column("Courier") { |row| row[0].presence || "Not recorded" }
          column("Claims") { |row| row[1] }
        end
      end
    end
  end
end
