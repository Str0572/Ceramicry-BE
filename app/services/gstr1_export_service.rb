require "csv"

# Month-wise GSTR-1 working files built from issued tax invoices and credit notes.
# Column names follow the GST offline utility so the data can be pasted in directly.
class Gstr1ExportService
  # Inter-state B2C invoices above this value are reported invoice-wise in B2CL
  # (threshold reduced from 2.5 lakh to 1 lakh from 1 Aug 2024).
  B2CL_THRESHOLD = 100_000.to_d
  REPORTS = %w[b2b b2cl b2cs hsn credit_notes].freeze

  def initialize(month)
    @from = month.beginning_of_month.in_time_zone("Asia/Kolkata").beginning_of_day
    @to = month.end_of_month.in_time_zone("Asia/Kolkata").end_of_day
    @seller_code = GstStateCodes.code_for(BusinessSetting.current.state)
  end

  def csv(report)
    raise ArgumentError, "Unknown report #{report}" unless REPORTS.include?(report)

    send("#{report}_csv")
  end

  private

  def invoices
    @invoices ||= Order.where.not(invoice_number: nil)
                       .where(invoice_issued_at: @from..@to)
                       .includes(:order_items, :billing_address, :shipping_address)
                       .order(:invoice_issued_at).to_a
  end

  def pos(order)
    code = order.place_of_supply_code.presence || GstStateCodes.code_for(order.place_of_supply) || @seller_code
    "#{code}-#{GstStateCodes.name_for(code)}"
  end

  def inter_state?(order)
    order.gst_type == "igst"
  end

  def date(order)
    order.invoice_issued_at.in_time_zone("Asia/Kolkata").strftime("%d-%b-%Y")
  end

  # Taxable value and tax per GST rate for one invoice, including the delivery charge.
  def rate_rows(order)
    rows = Hash.new { |h, k| h[k] = { taxable: 0.to_d, igst: 0.to_d, cgst: 0.to_d, sgst: 0.to_d } }
    order.order_items.each do |oi|
      next if oi.active_quantity <= 0

      ratio = oi.active_quantity.to_d / oi.quantity.to_d
      r = rows[oi.tax_rate.to_d]
      r[:taxable] += oi.taxable_value.to_d * ratio
      r[:igst] += oi.igst_amount.to_d * ratio
      r[:cgst] += oi.cgst_amount.to_d * ratio
      r[:sgst] += oi.sgst_amount.to_d * ratio
    end
    if order.shipping_taxable_value.to_d.positive?
      r = rows[order.shipping_tax_rate.to_d]
      tax = order.shipping_tax_amount.to_d
      r[:taxable] += order.shipping_taxable_value.to_d
      if inter_state?(order)
        r[:igst] += tax
      else
        r[:cgst] += (tax / 2).round(2)
        r[:sgst] += tax - (tax / 2).round(2)
      end
    end
    rows.transform_values { |v| v.transform_values { |x| x.round(2) } }
  end

  def b2b_csv
    ReportCsv.generate(with_bom: false) do |csv|
      csv << [ "GSTIN/UIN of Recipient", "Receiver Name", "Invoice Number", "Invoice date", "Invoice Value", "Place Of Supply",
              "Reverse Charge", "Applicable % of Tax Rate", "Invoice Type", "E-Commerce GSTIN", "Rate", "Taxable Value", "Cess Amount" ]
      invoices.select { |o| o.buyer_gstin.present? }.each do |o|
        rate_rows(o).each do |rate, v|
          csv << [ o.buyer_gstin, o.buyer_legal_name, o.invoice_number, date(o), o.total_amount.to_f, pos(o), "N", nil,
                  "Regular B2B", nil, rate.to_f, v[:taxable].to_f, 0 ]
        end
      end
    end
  end

  def b2cl_csv
    ReportCsv.generate(with_bom: false) do |csv|
      csv << [ "Invoice Number", "Invoice date", "Invoice Value", "Place Of Supply", "Applicable % of Tax Rate", "Rate",
              "Taxable Value", "Cess Amount", "E-Commerce GSTIN" ]
      b2cl_orders.each do |o|
        rate_rows(o).each do |rate, v|
          csv << [ o.invoice_number, date(o), o.total_amount.to_f, pos(o), nil, rate.to_f, v[:taxable].to_f, 0, nil ]
        end
      end
    end
  end

  def b2cl_orders
    invoices.select { |o| o.buyer_gstin.blank? && inter_state?(o) && o.total_amount.to_d > B2CL_THRESHOLD }
  end

  def b2cs_csv
    summary = Hash.new { |h, k| h[k] = 0.to_d }
    (invoices.select { |o| o.buyer_gstin.blank? } - b2cl_orders).each do |o|
      rate_rows(o).each { |rate, v| summary[[ pos(o), rate ]] += v[:taxable] }
    end
    # B2C credit notes reduce B2CS in the same month.
    credit_notes.reject { |cn| cn.order.buyer_gstin.present? }.each do |cn|
      cn_rate_rows(cn).each { |rate, taxable| summary[[ pos(cn.order), rate ]] -= taxable }
    end

    ReportCsv.generate(with_bom: false) do |csv|
      csv << [ "Type", "Place Of Supply", "Applicable % of Tax Rate", "Rate", "Taxable Value", "Cess Amount", "E-Commerce GSTIN" ]
      summary.sort.each { |(place, rate), taxable| csv << [ "OE", place, nil, rate.to_f, taxable.round(2).to_f, 0, nil ] }
    end
  end

  def hsn_csv
    summary = Hash.new { |h, k| h[k] = { qty: 0, value: 0.to_d, taxable: 0.to_d, igst: 0.to_d, cgst: 0.to_d, sgst: 0.to_d, desc: nil } }
    invoices.each do |o|
      o.order_items.each do |oi|
        next if oi.active_quantity <= 0

        ratio = oi.active_quantity.to_d / oi.quantity.to_d
        row = summary[[ oi.hsn_code, oi.tax_rate.to_d ]]
        row[:desc] ||= oi.product_name
        row[:qty] += oi.active_quantity
        row[:value] += oi.paid_amount.to_d * ratio
        row[:taxable] += oi.taxable_value.to_d * ratio
        row[:igst] += oi.igst_amount.to_d * ratio
        row[:cgst] += oi.cgst_amount.to_d * ratio
        row[:sgst] += oi.sgst_amount.to_d * ratio
      end
      next unless o.shipping_taxable_value.to_d.positive?

      # Delivery is part of the composite supply, so it is reported under the principal goods' HSN.
      principal = o.order_items.max_by(&:tax_rate)
      row = summary[[ principal&.hsn_code, o.shipping_tax_rate.to_d ]]
      row[:value] += o.shipping_amount.to_d
      row[:taxable] += o.shipping_taxable_value.to_d
      tax = o.shipping_tax_amount.to_d
      if inter_state?(o)
        row[:igst] += tax
      else
        row[:cgst] += (tax / 2).round(2)
        row[:sgst] += tax - (tax / 2).round(2)
      end
    end

    ReportCsv.generate(with_bom: false) do |csv|
      csv << [ "HSN", "Description", "UQC", "Total Quantity", "Total Value", "Rate", "Taxable Value",
              "Integrated Tax Amount", "Central Tax Amount", "State/UT Tax Amount", "Cess Amount" ]
      summary.sort_by { |(hsn, rate), _| [ hsn.to_s, rate ] }.each do |(hsn, rate), r|
        csv << [ hsn, r[:desc], "NOS-NUMBERS", r[:qty], r[:value].round(2).to_f, rate.to_f, r[:taxable].round(2).to_f,
                r[:igst].round(2).to_f, r[:cgst].round(2).to_f, r[:sgst].round(2).to_f, 0 ]
      end
    end
  end

  def credit_notes
    @credit_notes ||= CreditNote.where(issued_at: @from..@to).includes(order: :order_items).order(:issued_at).to_a
  end

  def cn_rate_rows(cn)
    lines = Array(cn.line_items)
    if lines.any?
      lines.group_by { |l| l["tax_rate"].to_d }.transform_values { |ls| ls.sum { |l| l["taxable_value"].to_d } }
    else
      { cn.order.order_items.maximum(:tax_rate).to_d => cn.subtotal_adjustment.to_d }
    end
  end

  def credit_notes_csv
    ReportCsv.generate(with_bom: false) do |csv|
      csv << [ "Section", "GSTIN/UIN of Recipient", "Receiver Name", "Note Number", "Note Date", "Original Invoice",
              "Note Type", "Place Of Supply", "Reverse Charge", "Note Value", "Rate", "Taxable Value", "Cess Amount" ]
      credit_notes.each do |cn|
        o = cn.order
        section = if o.buyer_gstin.present? then "CDNR"
        elsif inter_state?(o) && o.total_amount.to_d > B2CL_THRESHOLD then "CDNUR (B2CL)"
        else "B2CS adjustment"
        end
        cn_rate_rows(cn).each do |rate, taxable|
          csv << [ section, o.buyer_gstin, o.buyer_legal_name, cn.credit_note_number,
                  cn.issued_at.in_time_zone("Asia/Kolkata").strftime("%d-%b-%Y"), cn.original_invoice_number,
                  "C", pos(o), "N", cn.total_amount.to_f, rate.to_f, taxable.round(2).to_f, 0 ]
        end
      end
    end
  end
end
