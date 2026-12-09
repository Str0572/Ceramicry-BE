ActiveAdmin.register StockMovement do
  menu parent: "Inventory Control", priority: 1
  actions :index, :show

  includes :variant, :product, :order, :actor

  index do
    id_column
    column("SKU") { |m| m.variant ? link_to(m.variant.sku, admin_variant_path(m.variant)) : "-" }
    column("Product") { |m| m.product ? link_to(m.product.name, admin_product_path(m.product)) : "-" }
    column :movement_type do |m|
      status_tag m.movement_type
    end
    column :quantity_change
    column :previous_stock
    column :new_stock
    column :reason
    column("Order") { |m| m.order ? link_to(m.order.order_number, admin_order_path(m.order)) : "-" }
    column("Actor", &:actor_name)
    column :created_at
  end

  filter :movement_type, as: :select, collection: -> { StockMovement::MOVEMENT_TYPES }
  filter :variant_id, as: :select, collection: -> { Variant.active.order(:sku).pluck(:sku, :id) }
  filter :created_at
end

ActiveAdmin.register InventoryReservation do
  menu parent: "Inventory Control", priority: 2
  actions :index, :show

  includes :variant, :account, :order

  scope :all, default: true
  scope("Active") { |s| s.where(status: "active") }
  scope("Expired") { |s| s.where(status: "expired") }

  index do
    id_column
    column("SKU") { |r| r.variant&.sku }
    column("Order") { |r| r.order ? link_to(r.order.order_number, admin_order_path(r.order)) : "-" }
    column :quantity
    column :status do |r|
      status_tag r.status
    end
    column :expires_at
    column :confirmed_at
    column :released_at
  end

  action_item :release_expired, only: :index do
    link_to "Release Expired Reservations", release_expired_admin_inventory_reservations_path, method: :post
  end

  collection_action :release_expired, method: :post do
    count = InventoryReservationService.release_expired!
    redirect_to admin_inventory_reservations_path, notice: "Released #{count} expired reservations."
  end
end

ActiveAdmin.register InventoryAlert do
  menu parent: "Inventory Control", priority: 3
  actions :index, :show

  includes variant: :product

  scope :open_alerts, default: true
  scope :all

  index do
    id_column
    column("SKU") { |a| a.variant ? link_to(a.variant.sku, admin_variant_path(a.variant)) : "-" }
    column :alert_type do |a|
      status_tag a.alert_type
    end
    column :status do |a|
      status_tag a.status
    end
    column :stock_at_alert
    column :message
    column :created_at
    column("Action") do |a|
      link_to("Resolve", resolve_admin_inventory_alert_path(a), method: :post) if a.status != "resolved"
    end
  end

  member_action :resolve, method: :post do
    resource.resolve!
    redirect_to admin_inventory_alerts_path, notice: "Alert resolved."
  end
end

ActiveAdmin.register_page "Inventory Valuation Report" do
  menu parent: "Inventory Control", priority: 4

  content title: "Inventory Valuation & Stock Report" do
    variants = Variant.active.includes(:product).order(:sku)
    valued_variants = variants.select { |v| v.cost_price.present? }
    total_physical = variants.sum(&:stock_quantity)
    total_reserved = variants.sum(&:reserved_quantity)
    total_available = variants.sum(&:available_quantity)
    total_cost_value = valued_variants.sum { |v| v.stock_quantity.to_d * v.cost_price.to_d }
    total_retail_value = variants.sum { |v| v.stock_quantity.to_d * v.price.to_d }

    panel "Valuation Summary" do
      para "Active SKUs: #{variants.size} | Physical Units: #{total_physical} | Reserved: #{total_reserved} | Available: #{total_available}"
      para "Total Retail Value: ₹#{number_with_delimiter(total_retail_value.round(2))} | Cost Valuation (#{valued_variants.size}/#{variants.size} SKUs with Cost Price): ₹#{number_with_delimiter(total_cost_value.round(2))}"
    end

    panel "SKU Inventory Breakdown" do
      table_for variants do
        column("SKU") { |v| link_to v.sku, admin_variant_path(v) }
        column("Product") { |v| v.product&.name }
        column("Physical", &:stock_quantity)
        column("Reserved", &:reserved_quantity)
        column("Available", &:available_quantity)
        column("Reorder At", &:reorder_threshold)
        column("Cost Price") { |v| v.cost_price ? "₹#{v.cost_price}" : "Not Set" }
        column("Retail Price") { |v| "₹#{v.price}" }
        column("Cost Value") { |v| v.cost_price ? "₹#{(v.stock_quantity * v.cost_price).round(2)}" : "-" }
      end
    end
  end
end
