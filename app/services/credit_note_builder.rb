# Builds a GST credit note from the items actually returned (rate- and HSN-wise),
# falling back to a proportional split of the invoice when a refund is not tied to items.
class CreditNoteBuilder
  def self.build!(order:, refund:, reason:, return_request: nil)
    lines = item_lines(order, return_request)
    lines = proportional_lines(order, refund.amount.to_d) if lines.empty?

    CreditNote.create!(
      order: order,
      return_request: return_request,
      refund: refund,
      original_invoice_number: order.invoice_number,
      subtotal_adjustment: lines.sum { |l| l[:taxable_value] }.round(2),
      cgst_adjustment: lines.sum { |l| l[:cgst_amount] }.round(2),
      sgst_adjustment: lines.sum { |l| l[:sgst_amount] }.round(2),
      igst_adjustment: lines.sum { |l| l[:igst_amount] }.round(2),
      total_amount: refund.amount,
      line_items: lines.map { |l| l.transform_values { |v| v.is_a?(BigDecimal) ? v.to_f : v } },
      reason: reason,
      issued_at: Time.current
    )
  end

  def self.item_lines(order, return_request)
    return [] unless return_request

    return_request.return_items.includes(:order_item).map do |ri|
      oi = ri.order_item
      ratio = oi.quantity.to_i.positive? ? ri.quantity.to_d / oi.quantity.to_d : 0.to_d
      taxable = (oi.taxable_value.to_d * ratio).round(2)
      tax = (oi.tax_amount.to_d * ratio).round(2)
      split(order, tax).merge(
        description: oi.product_name_with_variant,
        hsn_code: oi.hsn_code,
        quantity: ri.quantity,
        tax_rate: oi.tax_rate.to_d,
        taxable_value: taxable,
        tax_amount: tax
      )
    end
  end

  def self.proportional_lines(order, amount)
    total = order.total_amount.to_d
    return [] unless total.positive?

    ratio = [ amount / total, 1.to_d ].min
    tax = (order.tax_amount.to_d * ratio).round(2)
    [ split(order, tax).merge(
      description: "Proportional adjustment against invoice #{order.invoice_number}",
      hsn_code: order.order_items.first&.hsn_code,
      quantity: nil,
      tax_rate: order.order_items.maximum(:tax_rate).to_d,
      taxable_value: (order.taxable_amount.to_d * ratio).round(2),
      tax_amount: tax
    ) ]
  end

  def self.split(order, tax)
    if order.gst_type == "cgst_sgst"
      cgst = (tax / 2).round(2)
      { cgst_amount: cgst, sgst_amount: (tax - cgst).round(2), igst_amount: 0.to_d }
    else
      { cgst_amount: 0.to_d, sgst_amount: 0.to_d, igst_amount: tax }
    end
  end
end
