class GstCalculator
  def self.calculate_for_items(items:, shipping_state:, seller_state: nil)
    seller = (seller_state.presence || BusinessSetting.current.state).to_s.strip
    supply_state = shipping_state.to_s.strip
    intra_state = seller.present? && supply_state.present? && seller.casecmp?(supply_state)
    gst_type = intra_state ? "cgst_sgst" : "igst"

    item_breakdowns = {}
    total_taxable = 0.to_d
    total_tax = 0.to_d
    total_cgst = 0.to_d
    total_sgst = 0.to_d
    total_igst = 0.to_d

    Array(items).each do |item|
      product = item.respond_to?(:product) ? item.product : nil
      variant = item.respond_to?(:variant) ? item.variant : nil
      qty = item.respond_to?(:qty) ? item.qty.to_i : item.quantity.to_i
      unit_price = (item.respond_to?(:unit_price) && item.unit_price.present? ? item.unit_price : variant&.price || 0).to_d
      rate = (product&.tax_rate || 0).to_d
      inclusive = product&.tax_inclusive? || false

      gross_line = (unit_price * qty).round(2)

      if rate <= 0
        taxable = gross_line
        tax = 0.to_d
      elsif inclusive
        taxable = (gross_line / (1 + rate / 100.0)).round(2)
        tax = (gross_line - taxable).round(2)
      else
        taxable = gross_line
        tax = (taxable * rate / 100.0).round(2)
      end

      if intra_state
        cgst = (tax / 2.0).round(2)
        sgst = (tax - cgst).round(2)
        igst = 0.to_d
      else
        cgst = 0.to_d
        sgst = 0.to_d
        igst = tax
      end

      key = item.respond_to?(:id) && item.id ? item.id : item.object_id
      item_breakdowns[key] = {
        taxable_value: taxable,
        tax_rate: rate,
        tax_amount: tax,
        cgst_amount: cgst,
        sgst_amount: sgst,
        igst_amount: igst,
        tax_inclusive: inclusive,
        hsn_code: product&.hsn_code || "69111010"
      }

      total_taxable += taxable
      total_tax += tax
      total_cgst += cgst
      total_sgst += sgst
      total_igst += igst
    end

    {
      gst_type: gst_type,
      seller_state: seller,
      place_of_supply: supply_state.presence || seller,
      taxable_subtotal: total_taxable.round(2),
      tax_amount: total_tax.round(2),
      cgst_amount: total_cgst.round(2),
      sgst_amount: total_sgst.round(2),
      igst_amount: total_igst.round(2),
      items: item_breakdowns
    }
  end
end
