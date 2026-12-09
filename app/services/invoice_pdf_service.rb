require "prawn"
require "prawn/table"

class InvoicePdfService
  def self.generate_invoice_pdf(order)
    order.assign_invoice_number! unless order.invoice_number.present?
    settings = BusinessSetting.current
    billing = order.billing_address
    shipping = order.shipping_address

    Prawn::Document.new(page_size: "A4", margin: 36) do |pdf|
      pdf.font_size 18
      pdf.text settings.legal_name.upcase, style: :bold
      pdf.font_size 9
      pdf.text settings.address.to_s if settings.address.present?
      gst_parts = []
      gst_parts << "GSTIN: #{settings.gstin}" if settings.gstin.present?
      gst_parts << "PAN: #{settings.pan}" if settings.pan.present?
      gst_parts << "State: #{settings.state}" if settings.state.present?
      pdf.text gst_parts.join(" | ") if gst_parts.any?
      pdf.text "Support: #{settings.support_email} | #{settings.support_phone}"
      pdf.move_down 14

      pdf.stroke_horizontal_rule
      pdf.move_down 10

      pdf.font_size 13
      pdf.text "TAX INVOICE", style: :bold
      pdf.font_size 9
      meta_rows = [
        ["Invoice Number:", order.invoice_number, "Order Number:", order.order_number],
        ["Invoice Date:", (order.invoice_issued_at || order.created_at).in_time_zone("Asia/Kolkata").strftime("%d %b %Y"), "Payment Method:", order.payment_method.to_s.humanize],
        ["Place of Supply:", order.place_of_supply.presence || shipping&.state || settings.state, "Payment Status:", order.payment_status.to_s.humanize]
      ]
      pdf.table(meta_rows, width: pdf.bounds.width, cell_style: { borders: [], padding: [2, 4, 2, 0] })
      pdf.move_down 10

      addr_rows = [
        [
          "Billed To:\n#{format_address(billing, order.account)}",
          "Shipped To:\n#{format_address(shipping, order.account)}"
        ]
      ]
      pdf.table(addr_rows, width: pdf.bounds.width, cell_style: { padding: 6, border_width: 0.5, border_color: "CCCCCC" })
      pdf.move_down 12

      table_data = [["#", "Item & Variant", "HSN", "Qty", "Rate", "GST %", "CGST", "SGST", "IGST", "Total"]]
      order.order_items.includes(:product, :variant).each_with_index do |item, idx|
        next if item.active_quantity <= 0

        table_data << [
          (idx + 1).to_s,
          [item.product_name, item.variant_details].compact_blank.join(" - "),
          item.hsn_code.presence || item.product&.hsn_code || "69111010",
          item.active_quantity.to_s,
          format_inr(item.unit_price),
          "#{item.tax_rate.to_f}%",
          format_inr(item.cgst_amount),
          format_inr(item.sgst_amount),
          format_inr(item.igst_amount),
          format_inr(item.total_price + (item.tax_inclusive? ? 0 : item.tax_amount))
        ]
      end

      pdf.table(table_data, header: true, width: pdf.bounds.width, cell_style: { size: 8, padding: 4, border_width: 0.5, border_color: "DDDDDD" }) do
        row(0).font_style = :bold
        row(0).background_color = "F3F4F6"
      end
      pdf.move_down 12

      summary_rows = [
        ["Subtotal", format_inr(order.subtotal)],
        ["Discount", "-#{format_inr(order.discount_amount.to_d + order.automatic_discount_amount.to_d)}"],
        ["CGST", format_inr(order.cgst_amount)],
        ["SGST", format_inr(order.sgst_amount)],
        ["IGST", format_inr(order.igst_amount)],
        ["Total Tax", format_inr(order.tax_amount)],
        ["Shipping Charges", format_inr(order.shipping_amount)],
        ["Grand Total", format_inr(order.total_amount)]
      ]
      pdf.table(summary_rows, position: :right, width: 240, cell_style: { size: 9, padding: [3, 6], border_width: 0.5, border_color: "DDDDDD" }) do
        row(-1).font_style = :bold
        row(-1).background_color = "F3F4F6"
        column(1).align = :right
      end

      pdf.move_down 24
      pdf.font_size 8
      pdf.text "This is a computer-generated GST tax invoice issued by #{settings.legal_name} and does not require a physical signature.", align: :center, color: "666666"
    end.render
  end

  def self.generate_credit_note_pdf(credit_note)
    order = credit_note.order
    settings = BusinessSetting.current

    Prawn::Document.new(page_size: "A4", margin: 36) do |pdf|
      pdf.font_size 18
      pdf.text "#{settings.legal_name.upcase} - CREDIT NOTE", style: :bold
      pdf.font_size 9
      pdf.text "GSTIN: #{settings.gstin}" if settings.gstin.present?
      pdf.text settings.address.to_s if settings.address.present?
      pdf.move_down 10
      pdf.stroke_horizontal_rule
      pdf.move_down 10

      pdf.table([
        ["Credit Note #:", credit_note.credit_note_number, "Issued Date:", credit_note.issued_at.in_time_zone("Asia/Kolkata").strftime("%d %b %Y")],
        ["Original Invoice #:", credit_note.original_invoice_number || "-", "Order #:", order.order_number],
        ["Reason:", credit_note.reason, "Customer:", order.account&.full_name || "-"]
      ], width: pdf.bounds.width, cell_style: { borders: [], padding: [3, 4] })

      pdf.move_down 16
      pdf.table([
        ["Taxable Value Adjustment", format_inr(credit_note.subtotal_adjustment)],
        ["CGST Adjustment", format_inr(credit_note.cgst_adjustment)],
        ["SGST Adjustment", format_inr(credit_note.sgst_adjustment)],
        ["IGST Adjustment", format_inr(credit_note.igst_adjustment)],
        ["Total Credit Note Value", format_inr(credit_note.total_amount)]
      ], width: pdf.bounds.width, cell_style: { size: 9, padding: 6, border_width: 0.5, border_color: "DDDDDD" }) do
        row(-1).font_style = :bold
        row(-1).background_color = "F3F4F6"
        column(1).align = :right
      end
    end.render
  end

  def self.format_address(addr, account)
    return account&.full_name.to_s unless addr

    [
      addr.name,
      addr.phone,
      addr.address_line1,
      addr.address_line2,
      "#{addr.city}, #{addr.state} - #{addr.pincode}",
      addr.country
    ].compact_blank.join("\n")
  end

  def self.format_inr(amount)
    "INR #{format('%.2f', amount.to_d)}"
  end
end
