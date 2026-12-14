require "prawn"
require "prawn/table"

# GST tax invoice and credit note PDFs (Rule 46 / Rule 53 of the CGST Rules) in Tally GST Tax Invoice layout.
class InvoicePdfService
  class InvoiceNotIssued < StandardError; end

  LOGO_PATH = Rails.root.join("app/assets/images/logo.png").freeze

  def self.generate_invoice_pdf(order)
    raise InvoiceNotIssued, "Tax invoice is issued when the order is shipped" if order.invoice_number.blank?

    settings = BusinessSetting.current
    billing = order.billing_address
    shipping = order.shipping_address
    shipment = order.shiprocket_shipment
    intra = order.gst_type == "cgst_sgst"
    tz_date = ->(dt) { dt ? dt.in_time_zone("Asia/Kolkata").strftime("%d-%b-%y") : "-" }

    Prawn::Document.new(page_size: "A4", margin: 28) do |pdf|
      pdf.font "Helvetica"
      pdf.fill_color "111111"
      pdf.stroke_color "333333"

      pdf.text "Tax Invoice", size: 13, style: :bold, align: :center
      pdf.move_down 5

      total_w = pdf.bounds.width
      left_w = (total_w * 0.51).round(2)
      right_w = (total_w - left_w).round(2)

      # --- LEFT HEADER STACK: Seller (with logo), Consignee (Ship to), Buyer (Bill to) ---
      seller_lines = seller_block(settings)
      seller_cell =
        if File.exist?(LOGO_PATH)
          pdf.make_table(
            [ [ { image: LOGO_PATH.to_s, fit: [ 44, 44 ] }, { content: seller_lines, inline_format: true } ] ],
            column_widths: [ 50, left_w - 60 ],
            cell_style: { borders: [], padding: [ 0, 2, 0, 0 ], size: 8, leading: 1.8 }
          )
        else
          { content: seller_lines, inline_format: true }
        end

      ship_state_code = shipping&.state_code.presence || GstStateCodes.code_for(shipping&.state)
      ship_block = address_block("Consignee (Ship to)", shipping, order.account, order.buyer_gstin, ship_state_code)

      bill_addr = billing || shipping
      bill_state_code = bill_addr&.state_code.presence || GstStateCodes.code_for(bill_addr&.state)
      bill_name_override = order.buyer_legal_name.presence
      bill_block = address_block("Buyer (Bill to)", bill_addr, order.account, order.buyer_gstin, bill_state_code, name_override: bill_name_override)

      left_table = pdf.make_table(
        [
          [ seller_cell ],
          [ { content: ship_block, inline_format: true } ],
          [ { content: bill_block, inline_format: true } ]
        ],
        width: left_w,
        cell_style: { border_width: 0.6, border_color: "333333", padding: [ 5, 6 ], size: 8, leading: 1.8 }
      )

      # --- RIGHT HEADER GRID: Invoice & Dispatch Metadata ---
      r_half = (right_w / 2.0).round(2)
      r_other = (right_w - r_half).round(2)
      pay_terms = order.cash_on_delivery? ? "Cash on Delivery" : "Prepaid (#{order.payment_method.to_s.humanize})"
      destination = [ shipping&.city, shipping&.state ].compact_blank.join(", ").presence || "-"
      courier_name = shipment&.courier_name.presence || (order.shipped_at ? "Shiprocket" : "-")
      awb_text = shipment&.awb_code.presence || "-"
      dispatch_date = order.shipped_at || shipment&.picked_up_at || order.invoice_issued_at

      terms_height = [ left_table.height - right_top_height(pdf, r_half, r_other, order, pay_terms, destination, courier_name, awb_text, dispatch_date, tz_date), 54 ].max
      right_table = pdf.make_table(
        right_meta_rows(order, pay_terms, destination, courier_name, awb_text, dispatch_date, tz_date) +
        [ [ { content: "<font size='7' color='#555555'>Terms of Delivery</font>\nInsured studio courier packaging. Standard Ceramicry return terms apply.", colspan: 2, inline_format: true, height: terms_height } ] ],
        column_widths: [ r_half, r_other ],
        cell_style: { border_width: 0.6, border_color: "333333", padding: [ 4, 5 ], size: 8, leading: 1.6 }
      )

      pdf.table(
        [ [ left_table, right_table ] ],
        width: total_w,
        cell_style: { borders: [], padding: 0 }
      )

      # --- ITEMS PARTICULARS TABLE (7 Columns matching Tally GST Invoice) ---
      col_widths = [ 26, total_w - 26 - 56 - 52 - 64 - 28 - 80, 56, 52, 64, 28, 80 ]
      item_rows = [
        [
          { content: "Sl\nNo.", align: :center, font_style: :bold },
          { content: "Particulars", align: :left, font_style: :bold },
          { content: "HSN/SAC", align: :center, font_style: :bold },
          { content: "Quantity", align: :right, font_style: :bold },
          { content: "Rate", align: :right, font_style: :bold },
          { content: "per", align: :center, font_style: :bold },
          { content: "Amount", align: :right, font_style: :bold }
        ]
      ]

      line_no = 0
      total_qty = 0
      hsn_groups = Hash.new { |h, k| h[k] = { taxable: 0.to_d, cgst: 0.to_d, sgst: 0.to_d, igst: 0.to_d } }
      tax_rates_seen = []

      order.order_items.includes(:product, :variant).each do |item|
        next if item.active_quantity <= 0

        ratio = item.quantity.to_i.positive? ? item.active_quantity.to_d / item.quantity.to_d : 0.to_d
        line_no += 1
        qty = item.active_quantity.to_i
        total_qty += qty

        taxable = (item.taxable_value.to_d * ratio).round(2)
        unit_taxable = qty.positive? ? (taxable / qty.to_d).round(2) : 0.to_d
        discount_line = (item.discount_amount.to_d * ratio).round(2)
        hsn = item.hsn_code.presence || "69111010"
        rate_pct = item.tax_rate.to_d.round(2)
        tax_rates_seen << rate_pct

        desc = "<b>#{escape_prawn(item.product_name)}</b>"
        desc += "\n<font size='7' color='#555555'><i>#{escape_prawn(item.variant_details)}</i></font>" if item.variant_details.present?
        desc += "\n<font size='7' color='#666666'><i>Net after discount: -Rs. #{inr_num(discount_line)}</i></font>" if discount_line.positive?

        item_rows << [
          { content: line_no.to_s, align: :center },
          { content: desc, inline_format: true },
          { content: hsn, align: :center },
          { content: "#{qty} Nos", align: :right, font_style: :bold },
          { content: inr_num(unit_taxable), align: :right },
          { content: "Nos", align: :center },
          { content: inr_num(taxable), align: :right, font_style: :bold }
        ]

        grp = hsn_groups[[ hsn, rate_pct ]]
        grp[:taxable] += taxable
        grp[:cgst] += (item.cgst_amount.to_d * ratio).round(2)
        grp[:sgst] += (item.sgst_amount.to_d * ratio).round(2)
        grp[:igst] += (item.igst_amount.to_d * ratio).round(2)
      end

      if order.shipping_amount.to_d.positive?
        ship_taxable = order.shipping_taxable_value.to_d.round(2)
        ship_tax = order.shipping_tax_amount.to_d.round(2)
        ship_hsn = order.order_items.first&.hsn_code.presence || "69111010"
        ship_rate = order.shipping_tax_rate.to_d.round(2)
        tax_rates_seen << ship_rate

        item_rows << [
          { content: (line_no + 1).to_s, align: :center },
          { content: "<b>Delivery &amp; Packaging Charges</b>\n<font size='7' color='#555555'><i>Composite courier supply</i></font>", inline_format: true },
          { content: ship_hsn, align: :center },
          { content: "", align: :right },
          { content: inr_num(ship_taxable), align: :right },
          { content: "", align: :center },
          { content: inr_num(ship_taxable), align: :right, font_style: :bold }
        ]

        grp = hsn_groups[[ ship_hsn, ship_rate ]]
        grp[:taxable] += ship_taxable
        if intra
          half_ship = (ship_tax / 2).round(2)
          grp[:cgst] += half_ship
          grp[:sgst] += (ship_tax - half_ship)
        else
          grp[:igst] += ship_tax
        end
      end

      # Tax summary lines inside Particulars (Tally style)
      unique_rates = tax_rates_seen.uniq
      if intra
        half_rate_label = unique_rates.size == 1 ? fmt_pct(unique_rates.first / 2) : "-"
        item_rows << tax_particulars_row("CGST (Central Tax)", half_rate_label, order.cgst_amount)
        item_rows << tax_particulars_row("SGST (State Tax)", half_rate_label, order.sgst_amount)
      else
        full_rate_label = unique_rates.size == 1 ? fmt_pct(unique_rates.first) : "-"
        item_rows << tax_particulars_row("IGST (Integrated Tax)", full_rate_label, order.igst_amount)
      end

      item_rows << [
        { content: "", borders: [ :top, :bottom, :left, :right ] },
        { content: "Total", align: :right, font_style: :bold },
        { content: "" },
        { content: "#{total_qty} Nos", align: :right, font_style: :bold },
        { content: "" },
        { content: "" },
        { content: "Rs. #{inr_num(order.total_amount)}", align: :right, font_style: :bold }
      ]

      pdf.table(
        item_rows,
        header: true,
        column_widths: col_widths,
        cell_style: { size: 8, padding: [ 4, 5 ], border_width: 0.6, border_color: "333333" }
      ) do |t|
        t.row(0).background_color = "FAF6F0"
        t.row(-1).background_color = "FAF6F0"
      end

      # --- AMOUNT CHARGEABLE IN WORDS ---
      words_total = AmountInWords.inr(order.total_amount).sub(/\ARupees\s+/, "INR ")
      pdf.table(
        [
          [
            { content: "Amount Chargeable (in words)\n<b>#{escape_prawn(words_total)}</b>", inline_format: true, borders: [ :top, :bottom, :left ] },
            { content: "<i>E. &amp; O.E</i>", align: :right, inline_format: true, borders: [ :top, :bottom, :right ] }
          ]
        ],
        column_widths: [ total_w - 80, 80 ],
        cell_style: { size: 8, padding: [ 5, 6 ], border_width: 0.6, border_color: "333333" }
      )

      # --- HSN / SAC TAX SUMMARY TABLE ---
      render_hsn_summary_table(pdf, total_w, hsn_groups, intra, order)

      # --- TAX AMOUNT IN WORDS + DECLARATION & AUTHORISED SIGNATORY ---
      tax_words = AmountInWords.inr(order.tax_amount).sub(/\ARupees\s+/, "INR ")
      pdf.table(
        [
          [ { content: "Tax Amount (in words) : <b>#{escape_prawn(tax_words)}</b>", colspan: 2, inline_format: true } ],
          [
            { content: "<font size='7' color='#555555'>Declaration</font>\nWe declare that this invoice shows the actual price of the goods described and that all particulars are true and correct.", inline_format: true, padding: [ 6, 6 ] },
            { content: "<b>for #{escape_prawn(settings.legal_name.upcase)}</b>\n\n\nAuthorised Signatory", align: :right, inline_format: true, padding: [ 6, 8 ] }
          ]
        ],
        column_widths: [ (total_w * 0.56).round(2), (total_w - (total_w * 0.56).round(2)).round(2) ],
        cell_style: { size: 8, padding: [ 5, 6 ], border_width: 0.6, border_color: "333333" }
      )

      pdf.move_down 6
      pdf.text "This is a Computer Generated Invoice", align: :center, size: 7.5, color: "555555"
    end.render
  end

  def self.generate_credit_note_pdf(credit_note)
    order = credit_note.order
    settings = BusinessSetting.current
    intra = order.gst_type == "cgst_sgst"

    Prawn::Document.new(page_size: "A4", margin: 28) do |pdf|
      pdf.font "Helvetica"
      pdf.fill_color "111111"
      pdf.stroke_color "333333"

      pdf.text "Credit Note", size: 13, style: :bold, align: :center
      pdf.move_down 5

      total_w = pdf.bounds.width
      seller_lines = seller_block(settings)
      seller_cell =
        if File.exist?(LOGO_PATH)
          pdf.make_table(
            [ [ { image: LOGO_PATH.to_s, fit: [ 44, 44 ] }, { content: seller_lines, inline_format: true } ] ],
            column_widths: [ 50, total_w - 64 ],
            cell_style: { borders: [], padding: [ 0, 2, 0, 0 ], size: 8, leading: 1.8 }
          )
        else
          { content: seller_lines, inline_format: true }
        end

      pdf.table([ [ seller_cell ] ], width: total_w, cell_style: { border_width: 0.6, border_color: "333333", padding: [ 6, 8 ] })

      pdf.table(
        [
          [ meta_cell("Credit Note No.", credit_note.credit_note_number, bold: true), meta_cell("Date", credit_note.issued_at.in_time_zone("Asia/Kolkata").strftime("%d-%b-%y"), bold: true) ],
          [ meta_cell("Against Invoice", credit_note.original_invoice_number || "-"), meta_cell("Order No.", order.order_number) ],
          [ meta_cell("Customer", order.buyer_legal_name.presence || order.billing_address&.name || "-"), meta_cell("Buyer GSTIN", order.buyer_gstin.presence || "Unregistered") ],
          [ meta_cell("Place of Supply", order.place_of_supply.to_s), meta_cell("Reason", credit_note.reason.to_s) ]
        ],
        column_widths: [ total_w / 2.0, total_w / 2.0 ],
        cell_style: { border_width: 0.6, border_color: "333333", padding: [ 4, 6 ], size: 8 }
      )

      lines = Array(credit_note.line_items)
      if lines.any?
        head = [ "Description", "HSN/SAC", "Qty", "GST %", "Taxable" ]
        head += intra ? [ "CGST", "SGST" ] : [ "IGST" ]
        rows = [ head ] + lines.map do |l|
          r = [ l["description"].to_s, l["hsn_code"].to_s, l["quantity"].to_s, "#{l['tax_rate']}%", inr_num(l["taxable_value"]) ]
          r + (intra ? [ inr_num(l["cgst_amount"]), inr_num(l["sgst_amount"]) ] : [ inr_num(l["igst_amount"]) ])
        end
        pdf.table(rows, header: true, width: total_w, cell_style: { size: 8, padding: [ 4, 5 ], border_width: 0.6, border_color: "333333" }) do |t|
          t.row(0).font_style = :bold
          t.row(0).background_color = "FAF6F0"
        end
      end

      totals = [ [ "Taxable adjustment", "Rs. #{inr_num(credit_note.subtotal_adjustment)}" ] ]
      totals += intra ? [ [ "CGST", "Rs. #{inr_num(credit_note.cgst_adjustment)}" ], [ "SGST", "Rs. #{inr_num(credit_note.sgst_adjustment)}" ] ] : [ [ "IGST", "Rs. #{inr_num(credit_note.igst_adjustment)}" ] ]
      totals << [ "Credit note total", "Rs. #{inr_num(credit_note.total_amount)}" ]
      pdf.table(totals, position: :right, width: 240, cell_style: { size: 8.5, padding: [ 4, 6 ], border_width: 0.6, border_color: "333333" }) do |t|
        t.row(-1).font_style = :bold
        t.row(-1).background_color = "FAF6F0"
        t.column(1).align = :right
      end

      pdf.move_down 6
      words = AmountInWords.inr(credit_note.total_amount).sub(/\ARupees\s+/, "INR ")
      pdf.text "Amount in words: #{words}", size: 8, style: :bold
      pdf.move_down 14
      pdf.text "This is a Computer Generated Credit Note", align: :center, size: 7.5, color: "555555"
    end.render
  end

  def self.seller_block(settings)
    code = GstStateCodes.code_for(settings.state)
    lines = [ "<b>#{escape_prawn(settings.legal_name.upcase)}</b>" ]
    lines << escape_prawn(settings.address) if settings.address.present?
    lines << "GSTIN/UIN: #{escape_prawn(settings.gstin.presence || 'Not Registered')}"
    lines << "PAN: #{escape_prawn(settings.pan)}" if settings.pan.present?
    lines << "State Name : #{escape_prawn(settings.state)}#{code ? ", Code : #{code}" : ''}"
    lines << "E-Mail : #{escape_prawn(settings.support_email)}"
    lines << "Phone : #{escape_prawn(settings.support_phone)}" if settings.support_phone.present?
    lines.join("\n")
  end

  def self.address_block(heading, addr, account, buyer_gstin, state_code, name_override: nil)
    recipient = name_override.presence || addr&.name.presence || account&.full_name.presence || "Customer"
    lines = [ "<font size='7.5' color='#555555'>#{heading}</font>" ]
    lines << "<b>#{escape_prawn(recipient)}</b>"
    if addr
      lines << escape_prawn(addr.address_line1) if addr.address_line1.present?
      lines << escape_prawn(addr.address_line2) if addr.address_line2.present?
      city_pin = [ addr.city, addr.pincode ].compact_blank.join("-")
      lines << escape_prawn(city_pin) if city_pin.present?
      lines << "Phone : #{escape_prawn(addr.phone)}" if addr.phone.present?
      lines << "GSTIN/UIN : #{escape_prawn(buyer_gstin.presence || 'Unregistered')}"
      lines << "State Name : #{escape_prawn(addr.state)}#{state_code ? ", Code : #{state_code}" : ''}"
    end
    lines.join("\n")
  end

  def self.meta_cell(label, value, bold: false)
    val_text = escape_prawn(value.to_s.presence || "-")
    formatted_val = bold ? "<b>#{val_text}</b>" : val_text
    { content: "<font size='7' color='#555555'>#{escape_prawn(label)}</font>\n#{formatted_val}", inline_format: true }
  end

  def self.tax_particulars_row(label, rate_str, amount)
    [
      { content: "" },
      { content: "<b>#{escape_prawn(label)}</b>", align: :right, inline_format: true },
      { content: "" },
      { content: "" },
      { content: rate_str == "-" ? "" : "<i>#{rate_str}</i>", align: :right, inline_format: true },
      { content: rate_str == "-" ? "" : "%", align: :center },
      { content: inr_num(amount), align: :right, font_style: :bold }
    ]
  end

  def self.render_hsn_summary_table(pdf, total_w, hsn_groups, intra, order)
    if intra
      # HSN/SAC | Taxable Value | CGST Rate | CGST Amount | SGST Rate | SGST Amount | Total Tax Amount
      widths = [ 72, 95, 48, 72, 48, 72, total_w - 72 - 95 - 48 - 72 - 48 - 72 ]
      rows = [
        [
          { content: "HSN/SAC", rowspan: 2, align: :center, valign: :center, font_style: :bold },
          { content: "Taxable\nValue", rowspan: 2, align: :right, valign: :center, font_style: :bold },
          { content: "Central Tax (CGST)", colspan: 2, align: :center, font_style: :bold },
          { content: "State Tax (SGST)", colspan: 2, align: :center, font_style: :bold },
          { content: "Total\nTax Amount", rowspan: 2, align: :right, valign: :center, font_style: :bold }
        ],
        [
          { content: "Rate", align: :center, font_style: :bold },
          { content: "Amount", align: :right, font_style: :bold },
          { content: "Rate", align: :center, font_style: :bold },
          { content: "Amount", align: :right, font_style: :bold }
        ]
      ]

      hsn_groups.each do |(hsn, rate_pct), vals|
        half_pct = fmt_pct(rate_pct / 2)
        tax_sum = vals[:cgst] + vals[:sgst]
        rows << [
          { content: hsn, align: :left },
          { content: inr_num(vals[:taxable]), align: :right },
          { content: "#{half_pct}%", align: :center },
          { content: inr_num(vals[:cgst]), align: :right },
          { content: "#{half_pct}%", align: :center },
          { content: inr_num(vals[:sgst]), align: :right },
          { content: inr_num(tax_sum), align: :right }
        ]
      end

      rows << [
        { content: "Total", align: :right, font_style: :bold },
        { content: inr_num(order.taxable_amount), align: :right, font_style: :bold },
        { content: "" },
        { content: inr_num(order.cgst_amount), align: :right, font_style: :bold },
        { content: "" },
        { content: inr_num(order.sgst_amount), align: :right, font_style: :bold },
        { content: inr_num(order.tax_amount), align: :right, font_style: :bold }
      ]
    else
      # HSN/SAC | Taxable Value | IGST Rate | IGST Amount | Total Tax Amount
      widths = [ 110, 115, 70, 110, total_w - 110 - 115 - 70 - 110 ]
      rows = [
        [
          { content: "HSN/SAC", rowspan: 2, align: :center, valign: :center, font_style: :bold },
          { content: "Taxable\nValue", rowspan: 2, align: :right, valign: :center, font_style: :bold },
          { content: "Integrated Tax (IGST)", colspan: 2, align: :center, font_style: :bold },
          { content: "Total\nTax Amount", rowspan: 2, align: :right, valign: :center, font_style: :bold }
        ],
        [
          { content: "Rate", align: :center, font_style: :bold },
          { content: "Amount", align: :right, font_style: :bold }
        ]
      ]

      hsn_groups.each do |(hsn, rate_pct), vals|
        rows << [
          { content: hsn, align: :left },
          { content: inr_num(vals[:taxable]), align: :right },
          { content: "#{fmt_pct(rate_pct)}%", align: :center },
          { content: inr_num(vals[:igst]), align: :right },
          { content: inr_num(vals[:igst]), align: :right }
        ]
      end

      rows << [
        { content: "Total", align: :right, font_style: :bold },
        { content: inr_num(order.taxable_amount), align: :right, font_style: :bold },
        { content: "" },
        { content: inr_num(order.igst_amount), align: :right, font_style: :bold },
        { content: inr_num(order.tax_amount), align: :right, font_style: :bold }
      ]
    end

    pdf.table(
      rows,
      column_widths: widths,
      cell_style: { size: 7.5, padding: [ 3.5, 4 ], border_width: 0.6, border_color: "333333" }
    ) do |t|
      t.row(0..1).background_color = "FAF6F0"
      t.row(-1).background_color = "FAF6F0"
    end
  end

  def self.right_meta_rows(order, pay_terms, destination, courier_name, awb_text, dispatch_date, tz_date)
    [
      [ meta_cell("Invoice No.", order.invoice_number, bold: true), meta_cell("Dated", tz_date.call(order.invoice_issued_at || order.created_at), bold: true) ],
      [ meta_cell("Delivery Note", awb_text), meta_cell("Mode/Terms of Payment", pay_terms) ],
      [ meta_cell("Reference No. & Date.", "#{order.order_number} / #{tz_date.call(order.created_at)}"), meta_cell("Other References", order.payment_status.to_s.humanize) ],
      [ meta_cell("Buyer's Order No.", order.order_number, bold: true), meta_cell("Dated", tz_date.call(order.created_at)) ],
      [ meta_cell("Dispatch Doc No.", awb_text), meta_cell("Delivery Note Date", tz_date.call(dispatch_date)) ],
      [ meta_cell("Dispatched through", courier_name), meta_cell("Destination", destination) ]
    ]
  end

  def self.right_top_height(pdf, r_half, r_other, order, pay_terms, destination, courier_name, awb_text, dispatch_date, tz_date)
    pdf.make_table(
      right_meta_rows(order, pay_terms, destination, courier_name, awb_text, dispatch_date, tz_date),
      column_widths: [ r_half, r_other ],
      cell_style: { border_width: 0.6, border_color: "333333", padding: [ 4, 5 ], size: 8, leading: 1.6 }
    ).height
  end

  def self.escape_prawn(str)
    str.to_s.gsub("&", "&amp;").gsub("<", "&lt;").gsub(">", "&gt;")
  end

  def self.fmt_pct(val)
    d = val.to_d.round(2)
    d == d.to_i ? d.to_i.to_s : d.to_s("F")
  end

  # Format number cleanly with Indian comma grouping (e.g., 10,00,000.00 / 2,437.88)
  def self.inr_num(amount)
    val = format("%.2f", amount.to_d)
    whole, frac = val.split(".")
    neg = whole.start_with?("-")
    digits = neg ? whole[1..] : whole
    if digits.length > 3
      last3 = digits[-3..]
      rest = digits[0..-4].reverse.gsub(/(\d{2})(?=\d)/, '\1,').reverse
      formatted = "#{rest},#{last3}.#{frac}"
    else
      formatted = "#{digits}.#{frac}"
    end
    neg ? "-#{formatted}" : formatted
  end

  def self.inr(amount)
    "Rs. #{inr_num(amount)}"
  end
end
