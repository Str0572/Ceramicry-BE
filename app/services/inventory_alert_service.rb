class InventoryAlertService
  def self.evaluate_variant(variant)
    return if variant.nil? || variant.deleted?

    avail = variant.available_quantity

    if avail <= 0
      create_alert_once(variant, "out_of_stock", avail, "SKU #{variant.sku} (#{variant.product&.name}) is out of stock.")
      resolve_alerts(variant, %w[low_stock critical_stock])
    elsif avail <= [ variant.low_stock_threshold / 2, 1 ].max
      create_alert_once(variant, "critical_stock", avail, "SKU #{variant.sku} (#{variant.product&.name}) is critically low (#{avail} left).")
      resolve_alerts(variant, %w[out_of_stock])
    elsif avail <= variant.low_stock_threshold
      create_alert_once(variant, "low_stock", avail, "SKU #{variant.sku} (#{variant.product&.name}) is low on stock (#{avail} left).")
      resolve_alerts(variant, %w[out_of_stock critical_stock])
    else
      resolve_alerts(variant, %w[out_of_stock critical_stock low_stock])
    end
  end

  def self.create_alert_once(variant, alert_type, stock, message)
    return if InventoryAlert.exists?(variant_id: variant.id, alert_type: alert_type, status: "open")

    InventoryAlert.create!(
      variant: variant,
      alert_type: alert_type,
      status: "open",
      stock_at_alert: stock,
      message: message
    )
    if alert_type == "out_of_stock"
      AlertService.notify(title: "Out of stock: #{variant.sku}", message: message, severity: "critical", context: { variant_id: variant.id })
    elsif alert_type == "critical_stock"
      AlertService.notify(title: "Critical low stock: #{variant.sku}", message: message, severity: "warning", context: { variant_id: variant.id })
    end
  end

  def self.resolve_alerts(variant, types)
    InventoryAlert.where(variant_id: variant.id, alert_type: types, status: "open")
                  .update_all(status: "resolved", resolved_at: Time.current)
  end
end
