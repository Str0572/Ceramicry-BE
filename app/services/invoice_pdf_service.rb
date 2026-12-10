require "prawn"
require "prawn/table"

# GST tax invoice and credit note PDFs (Rule 46 / Rule 53 of the CGST Rules).
class InvoicePdfService
  class InvoiceNotIssued < StandardError; end

  def self.generate_invoice_pdf(order)
    raise InvoiceNotIssued, "Tax invoice is issued when the order is shipped" if order.invoice_number.blank?

    settings = BusinessSetting.current
    billing = order.billing_address
    shipping = order.shipping_address
    intra = order.gst_type == "cgst_sgst"

    Prawn::Document.new(page_size: "A4", margin: 32) do |pdf|
      header(pdf, settings, "TAX INVOICE")

      pos_code = order.place_of_supply_code.presence || GstStateCodes.code_for(order.place_of_supply)
      meta_rows = [
        [ "Invoice No:", order.invoice_number, "Order No:", order.order_number ],
        [ "Invoice Date:", (order.invoice_issued_at || order.created_at).in_time_zone("Asia/Kolkata").strftime("%d %b %Y"), "Order Date:", order.created_at.in_time_zone("Asia/Kolkata").strftime("%d %b %Y") ],
        [ "Place of Supply:", [ order.place_of_supply, pos_code && "(#{pos_code})" ].compact.join(" "), "Payment:", "#{order.payment_method.to_s.humanize} (#{order.payment_status.to_s.humanize})" ],
        [ "Reverse Charge:", "No", "Supply Type:", order.buyer_gstin.present? ? "B2B" : "B2C" ]
      ]
      pdf.table(meta_rows, width: pdf.bounds.width, cell_style: { borders: [], padding: [ 2, 4, 2, 0 ], size: 8.5 })
      pdf.move_down 8

      billed = format_address(billing, order.account)
      billed = "#{order.buyer_legal_name}\nGSTIN: #{order.buyer_gstin}\n#{billed}" if order.buyer_gstin.present?
      pdf.table([ [ "Billed To:\n#{billed}", "Shipped To:\n#{format_address(shipping, order.account)}" ] ],
                width: pdf.bounds.width, cell_style: { padding: 6, border_width: 0.5, border_color: "CCCCCC", size: 8.5 })
      pdf.move_down 10

      head = [ "#", "Description", "HSN", "Qty", "Rate", "Discount", "Taxable", "GST %" ]
      head += intra ? [ "CGST", "SGST" ] : [ "IGST" ]
      head << "Total"
      rows = [ head ]
      line_no = 0

      order.order_items.includes(:product, :variant).each do |item|
        next if item.active_quantity <= 0

        ratio = item.quantity.to_i.positive? ? item.active_quantity.to_d / item.quantity.to_d : 0
        line_no += 1
        row = [
          line_no.to_s,
          [ item.product_name, item.variant_details ].compact_blank.join(" - "),
          item.hsn_code.to_s,
          item.active_quantity.to_s,
          inr(item.unit_price),
          inr(item.discount_amount.to_d * ratio),
          inr(item.taxable_value.to_d * ratio),
          "#{item.tax_rate.to_d.round(2).to_s('F')}%"
        ]
        row += intra ? [ inr(item.cgst_amount.to_d * ratio), inr(item.sgst_amount.to_d * ratio) ] : [ inr(item.igst_amount.to_d * ratio) ]
        row << inr(item.paid_amount.to_d * ratio)
        rows << row
      end

      if order.shipping_amount.to_d.positive?
        ship_tax = order.shipping_tax_amount.to_d
        row = [ (line_no + 1).to_s, "Delivery charges (part of composite supply)", order.order_items.first&.hsn_code.to_s, "1",
               inr(order.shipping_amount), inr(0), inr(order.shipping_taxable_value),
               "#{order.shipping_tax_rate.to_d.round(2).to_s('F')}%" ]
        if intra
          half = (ship_tax / 2).round(2)
          row += [ inr(half), inr(ship_tax - half) ]
        else
          row << inr(ship_tax)
        end
        row << inr(order.shipping_taxable_value.to_d + ship_tax)
        rows << row
      end

      pdf.table(rows, header: true, width: pdf.bounds.width,
                      cell_style: { size: 7.5, padding: 3, border_width: 0.5, border_color: "DDDDDD" }) do
        row(0).font_style = :bold
        row(0).background_color = "F3F4F6"
        columns(3..-1).align = :right
      end
      pdf.move_down 10

      summary = [
        [ "Gross value", inr(order.subtotal) ],
        [ "Less: discounts", "-#{inr(order.discount_amount.to_d + order.automatic_discount_amount.to_d)}" ],
        [ "Delivery charges", inr(order.shipping_amount) ],
        [ "Total taxable value", inr(order.taxable_amount) ]
      ]
      summary += intra ? [ [ "CGST", inr(order.cgst_amount) ], [ "SGST", inr(order.sgst_amount) ] ] : [ [ "IGST", inr(order.igst_amount) ] ]
      summary << [ "Invoice total", inr(order.total_amount) ]
      pdf.table(summary, position: :right, width: 250, cell_style: { size: 8.5, padding: [ 3, 6 ], border_width: 0.5, border_color: "DDDDDD" }) do
        row(-1).font_style = :bold
        row(-1).background_color = "F3F4F6"
        column(1).align = :right
      end
      pdf.move_down 6
      pdf.text "Amount in words: #{AmountInWords.inr(order.total_amount)}", size: 8.5, style: :italic

      footer(pdf, settings)
    end.render
  end

  def self.generate_credit_note_pdf(credit_note)
    order = credit_note.order
    settings = BusinessSetting.current
    intra = order.gst_type == "cgst_sgst"

    Prawn::Document.new(page_size: "A4", margin: 32) do |pdf|
      header(pdf, settings, "CREDIT NOTE")
      pdf.table([
        [ "Credit Note No:", credit_note.credit_note_number, "Date:", credit_note.issued_at.in_time_zone("Asia/Kolkata").strftime("%d %b %Y") ],
        [ "Against Invoice:", credit_note.original_invoice_number || "-", "Order No:", order.order_number ],
        [ "Place of Supply:", order.place_of_supply.to_s, "Customer:", order.buyer_legal_name.presence || order.billing_address&.name || "-" ],
        [ "Buyer GSTIN:", order.buyer_gstin.presence || "Unregistered", "Reason:", credit_note.reason ]
      ], width: pdf.bounds.width, cell_style: { borders: [], padding: [ 2, 4 ], size: 8.5 })
      pdf.move_down 10

      lines = Array(credit_note.line_items)
      if lines.any?
        head = [ "Description", "HSN", "Qty", "GST %", "Taxable" ]
        head += intra ? [ "CGST", "SGST" ] : [ "IGST" ]
        rows = [ head ] + lines.map do |l|
          r = [ l["description"].to_s, l["hsn_code"].to_s, l["quantity"].to_s, "#{l['tax_rate']}%", inr(l["taxable_value"]) ]
          r + (intra ? [ inr(l["cgst_amount"]), inr(l["sgst_amount"]) ] : [ inr(l["igst_amount"]) ])
        end
        pdf.table(rows, header: true, width: pdf.bounds.width, cell_style: { size: 8, padding: 4, border_width: 0.5, border_color: "DDDDDD" }) do
          row(0).font_style = :bold
          row(0).background_color = "F3F4F6"
        end
        pdf.move_down 10
      end

      totals = [ [ "Taxable value", inr(credit_note.subtotal_adjustment) ] ]
      totals += intra ? [ [ "CGST", inr(credit_note.cgst_adjustment) ], [ "SGST", inr(credit_note.sgst_adjustment) ] ] : [ [ "IGST", inr(credit_note.igst_adjustment) ] ]
      totals << [ "Credit note value", inr(credit_note.total_amount) ]
      pdf.table(totals, position: :right, width: 250, cell_style: { size: 9, padding: [ 3, 6 ], border_width: 0.5, border_color: "DDDDDD" }) do
        row(-1).font_style = :bold
        row(-1).background_color = "F3F4F6"
        column(1).align = :right
      end
      pdf.move_down 6
      pdf.text "Amount in words: #{AmountInWords.inr(credit_note.total_amount)}", size: 8.5, style: :italic
      footer(pdf, settings)
    end.render
  end

  def self.header(pdf, settings, title)
    pdf.font_size 16
    pdf.text settings.legal_name.upcase, style: :bold
    pdf.font_size 8.5
    pdf.text settings.address.to_s if settings.address.present?
    parts = []
    parts << "GSTIN: #{settings.gstin}" if settings.gstin.present?
    parts << "PAN: #{settings.pan}" if settings.pan.present?
    parts << "CIN: #{settings.cin}" if settings.cin.present?
    code = GstStateCodes.code_for(settings.state)
    parts << "State: #{settings.state}#{" (#{code})" if code}"
    pdf.text parts.join(" | ")
    pdf.text "Support: #{settings.support_email} | #{settings.support_phone}"
    pdf.move_down 8
    pdf.stroke_horizontal_rule
    pdf.move_down 8
    pdf.text title, style: :bold, size: 13
    pdf.move_down 4
  end

  def self.footer(pdf, settings)
    pdf.move_down 20
    pdf.text "This is a computer-generated document issued by #{settings.legal_name} and does not require a physical signature.",
             align: :center, color: "666666", size: 7.5
  end

  def self.format_address(addr, account)
    return account&.full_name.to_s unless addr

    state = addr.state_code.present? ? "#{addr.state} (#{addr.state_code})" : addr.state
    [ addr.name, addr.phone, addr.address_line1, addr.address_line2, "#{addr.city}, #{state} - #{addr.pincode}", addr.country ].compact_blank.join("\n")
  end

  def self.inr(amount)
    "Rs. #{format('%.2f', amount.to_d)}"
  end
end
