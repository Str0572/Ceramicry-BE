ActiveAdmin.register PaymentTransaction do
  menu parent: "Payments & Finance", priority: 1
  actions :index, :show

  includes :order, :account

  index do
    column :transaction_number
    column("Order") { |t| link_to t.order.order_number, admin_order_path(t.order) }
    column :gateway
    column :payment_method
    column :amount
    column :gateway_fee
    column :status do |t|
      status_tag t.status
    end
    column :gateway_payment_id
    column :verified_at
    column :created_at
  end

  filter :transaction_number
  filter :gateway
  filter :status, as: :select, collection: -> { PaymentTransaction::STATUSES }
  filter :created_at
end

ActiveAdmin.register Refund do
  menu parent: "Payments & Finance", priority: 2
  actions :index, :show

  includes :order, :payment_transaction, :return_request

  index do
    column :refund_number
    column("Order") { |r| link_to r.order.order_number, admin_order_path(r.order) }
    column :amount
    column :status do |r|
      status_tag r.status
    end
    column :reason
    column :gateway_refund_id
    column :processed_at
    column :created_at
  end

  filter :refund_number
  filter :status, as: :select, collection: -> { Refund::STATUSES }
  filter :created_at
end

ActiveAdmin.register CodCollection do
  menu parent: "Payments & Finance", label: "COD & Remittances", priority: 3
  permit_params :status, :collected_amount, :remitted_amount, :remittance_reference, :utr_number, :notes

  includes :order

  scope :all, default: true
  scope("Pending") { |s| s.where(status: "pending") }
  scope("Collected") { |s| s.where(status: "collected") }
  scope("Remitted / Settled") { |s| s.where(status: "remitted") }
  scope("Disputed") { |s| s.where(status: "disputed") }

  index do
    id_column
    column("Order") { |c| link_to c.order.order_number, admin_order_path(c.order) }
    column :awb_code
    column :courier_name
    column :expected_amount
    column :collected_amount
    column :remitted_amount
    column("Outstanding", &:outstanding_amount)
    column :status do |c|
      status_tag c.status
    end
    column :utr_number
    column :remittance_reference
    column :remitted_at
    actions
  end

  show do
    attributes_table do
      row("Order") { |c| link_to c.order.order_number, admin_order_path(c.order) }
      row :awb_code
      row :courier_name
      row :expected_amount
      row :collected_amount
      row :remitted_amount
      row :status do |c|
        status_tag c.status
      end
      row :utr_number
      row :remittance_reference
      row :collected_at
      row :remitted_at
      row :notes
      row :remittance_payload
    end

    if resource.status.in?(%w[pending collected disputed])
      panel "Record Verified Shiprocket COD Remittance" do
        render inline: <<-ERB
          <%= form_with url: mark_remitted_admin_cod_collection_path(resource), method: :post do |f| %>
            <div style="display: flex; gap: 10px; flex-wrap: wrap; align-items: center;">
              <%= text_field_tag :utr_number, resource.utr_number, placeholder: "Bank UTR / Settlement ID (required)", required: true %>
              <%= text_field_tag :remittance_reference, resource.remittance_reference, placeholder: "Shiprocket Remittance Batch Ref" %>
              <%= number_field_tag :remitted_amount, resource.expected_amount.to_f, step: "0.01", min: "0.01", required: true %>
              <%= f.submit "Record Verified Settlement", data: { confirm: "Confirm COD remittance settlement with verified UTR?" } %>
            </div>
          <% end %>
        ERB
      end
    end
  end

  member_action :mark_remitted, method: :post do
    utr = params[:utr_number].to_s.strip
    if utr.blank? && params[:remittance_reference].blank?
      redirect_to resource_path, alert: "Verified UTR or Shiprocket remittance reference is required." and return
    end

    amt = params[:remitted_amount].present? ? params[:remitted_amount].to_d : resource.expected_amount
    resource.update!(
      status: "remitted",
      collected_amount: resource.collected_amount.to_d.positive? ? resource.collected_amount : amt,
      remitted_amount: amt,
      collected_at: resource.collected_at || Time.current,
      remitted_at: Time.current,
      utr_number: utr.presence,
      remittance_reference: params[:remittance_reference].presence || utr
    )
    AuditLog.record!(
      action: "cod_remittance_recorded",
      resource: resource,
      actor: current_admin_user,
      after_data: { order_number: resource.order.order_number, remitted_amount: amt.to_f, utr_number: utr }
    )
    redirect_to resource_path, notice: "Verified COD remittance recorded."
  end
end

ActiveAdmin.register PaymentReconciliation do
  menu parent: "Payments & Finance", priority: 4
  actions :index, :show

  includes :order, :payment_transaction

  scope :all, default: true
  scope("Discrepancies") { |s| s.where(status: "discrepancy") }

  index do
    id_column
    column("Order") { |r| link_to r.order.order_number, admin_order_path(r.order) }
    column :reconciliation_date
    column :expected_amount
    column :gateway_amount
    column :gateway_fee
    column :settlement_amount
    column :status do |r|
      status_tag r.status
    end
    column :discrepancy_reason
  end
end

ActiveAdmin.register CreditNote do
  menu parent: "Payments & Finance", priority: 5
  actions :index, :show

  includes :order, :return_request, :refund

  index do
    column :credit_note_number
    column :original_invoice_number
    column("Order") { |c| link_to c.order.order_number, admin_order_path(c.order) }
    column :total_amount
    column :reason
    column :issued_at
    column("PDF") { |c| link_to "Download PDF", download_pdf_admin_credit_note_path(c) }
  end

  member_action :download_pdf, method: :get do
    pdf = InvoicePdfService.generate_credit_note_pdf(resource)
    send_data pdf, filename: "credit-note-#{resource.credit_note_number}.pdf", type: "application/pdf", disposition: "attachment"
  end
end

ActiveAdmin.register_page "Financial Reports" do
  menu parent: "Payments & Finance", priority: 6

  page_action :export_gst_csv, method: :get do
    csv_data = CSV.generate(headers: true) do |csv|
      csv << [ "Invoice #", "Order #", "Date", "Place of Supply", "GST Type", "Subtotal", "CGST", "SGST", "IGST", "Total Tax", "Grand Total", "Payment Status" ]
      Order.where.not(invoice_number: nil).order(invoice_issued_at: :desc).find_each do |o|
        csv << [ o.invoice_number, o.order_number, o.invoice_issued_at&.to_date, o.place_of_supply, o.gst_type, o.subtotal, o.cgst_amount, o.sgst_amount, o.igst_amount, o.tax_amount, o.total_amount, o.payment_status ]
      end
    end
    send_data csv_data, filename: "ceramicry-gst-tax-report-#{Date.current}.csv", type: "text/csv"
  end

  content title: "Financial, Gateway, COD & GST Tax Reports" do
    txns = PaymentTransaction.successful
    failed_txns = PaymentTransaction.where(status: "failed")
    refunds = Refund.where(status: %w[initiated completed])
    cod_all = CodCollection.all
    discrepancies = PaymentReconciliation.where(status: "discrepancy")

    tax_orders = Order.where.not(status: "cancelled")
    cgst_sum = tax_orders.sum(:cgst_amount).to_d
    sgst_sum = tax_orders.sum(:sgst_amount).to_d
    igst_sum = tax_orders.sum(:igst_amount).to_d

    columns do
      column do
        panel "Gateway & Settlement Summary" do
          para "Captured Online Payments: ₹#{number_with_delimiter(txns.sum(:amount).to_d.round(2))}"
          para "Gateway Fees Recorded: ₹#{number_with_delimiter(txns.sum(:gateway_fee).to_d.round(2))}"
          para "Failed Payment Attempts: #{failed_txns.count} (₹#{number_with_delimiter(failed_txns.sum(:amount).to_d.round(2))})"
          para "Total Refunds Issued: ₹#{number_with_delimiter(refunds.sum(:amount).to_d.round(2))}"
        end
      end
      column do
        panel "COD & Reconciliation Summary" do
          para "COD Expected Total: ₹#{number_with_delimiter(cod_all.sum(:expected_amount).to_d.round(2))}"
          para "COD Collected: ₹#{number_with_delimiter(cod_all.sum(:collected_amount).to_d.round(2))}"
          para "COD Pending Remittance: ₹#{number_with_delimiter(cod_all.where(status: %w[pending collected]).sum(:expected_amount).to_d.round(2))}"
          para "Reconciliation Discrepancies: #{discrepancies.count}"
        end
      end
      column do
        panel "GST Tax Liability Summary" do
          para "Total CGST: ₹#{number_with_delimiter(cgst_sum.round(2))}"
          para "Total SGST: ₹#{number_with_delimiter(sgst_sum.round(2))}"
          para "Total IGST: ₹#{number_with_delimiter(igst_sum.round(2))}"
          para "Total Credit Note Adjustments: -₹#{number_with_delimiter(CreditNote.sum(:total_amount).to_d.round(2))}"
          div { link_to "Export GST Tax Report CSV", admin_financial_reports_export_gst_csv_path, class: "button" }
        end
      end
    end

    panel "Daily Payment Transactions (Last 14 Days)" do
      daily_txns = txns.where("created_at >= ?", 14.days.ago).group("DATE(created_at)").sum(:amount)
      table_for daily_txns.to_a.sort_by(&:first).reverse do
        column("Date", &:first)
        column("Captured Amount") { |row| "₹#{number_with_delimiter(row[1].to_d.round(2))}" }
      end
    end
  end
end
