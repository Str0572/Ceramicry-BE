ActiveAdmin.register Product do
  permit_params :name, :slug, :sku, :hsn_code, :tax_category, :tax_inclusive, :processing_days,
                :tax_rate, :description, :material, :pieces_count, :brand, :is_featured, :is_new,
                :active, :views_count, :subcategory_id,
                product_features_attributes: [ :id, :name, :_destroy ],
                product_specifications_attributes: [ :id, :key, :value, :_destroy ],
                product_includes_attributes: [ :id, :item, :_destroy ]

  includes :variants, subcategory: :category
  config.batch_actions = true

  scope :active, default: true
  scope :inactive_only
  scope :featured
  scope("Low Stock") { |s| s.joins(:variants).where(variants: { deleted_at: nil }).where("variants.stock_quantity - variants.reserved_quantity > 0 AND variants.stock_quantity - variants.reserved_quantity <= variants.low_stock_threshold").distinct }
  scope("Out of Stock") { |s| s.joins(:variants).where(variants: { deleted_at: nil }).where("variants.stock_quantity - variants.reserved_quantity <= 0").distinct }
  scope :deleted_only

  index do
    selectable_column
    column :name do |product|
      link_to product.name, admin_product_path(product)
    end
    column :sku
    column :hsn_code
    column("GST %") { |p| "#{p.tax_rate.to_f}%" }
    column :active
    column("On website?") do |p|
      p.variants.active.any? ? status_tag("Visible", class: "ok") : status_tag("Hidden - no variant", class: "error")
    end
    column :material
    column("Subcategory") { |p| p.subcategory&.name }
    column("Available Stock") do |p|
      stock = p.total_stock
      color = stock.zero? ? "#c62828" : (stock <= 5 ? "#ed6c02" : "#2e7d32")
      span stock, style: "font-weight: bold; color: #{color};"
    end
    column :is_featured
    column :views_count
    actions
  end

  filter :name
  filter :sku
  filter :hsn_code
  filter :material
  filter :brand
  filter :active
  filter :is_featured
  filter :is_new
  filter :subcategory, as: :select, collection: -> { Subcategory.order(:name).pluck(:name, :id) }

  form do |f|
    f.inputs "Product Details" do
      f.input :name
      f.input :sku
      f.input :active
      f.input :hsn_code
      f.input :tax_rate, label: "GST Rate (%)"
      f.input :tax_category, as: :select, collection: %w[gst_standard gst_reduced gst_exempt]
      f.input :tax_inclusive
      f.input :processing_days
      f.input :description
      f.input :material
      f.input :pieces_count
      f.input :brand
      f.input :is_featured
      f.input :is_new
      f.input :subcategory_id, as: :select, collection: Subcategory.order(:name).pluck(:name, :id)
    end
    f.inputs "Features" do
      f.has_many :product_features, allow_destroy: true, new_record: "Add feature" do |ff|
        ff.input :name
      end
    end
    f.inputs "Specifications" do
      f.has_many :product_specifications, allow_destroy: true, new_record: "Add spec" do |ff|
        ff.input :key
        ff.input :value
      end
    end
    f.inputs "What's Included" do
      f.has_many :product_includes, allow_destroy: true, new_record: "Add included item" do |ff|
        ff.input :item
      end
    end
    f.actions
  end

  show do
    attributes_table do
      row :name
      row :slug
      row :sku
      row :active
      row :hsn_code
      row :tax_rate
      row :tax_category
      row :tax_inclusive
      row :processing_days
      row :description
      row :material
      row :pieces_count
      row :brand
      row :is_featured
      row :is_new
      row :views_count
      row("Available Stock", &:total_stock)
      row("Subcategory") { |p| p.subcategory&.name }
      row :deleted_at
    end

    if product.variants.active.none?
      div class: "flash flash_warning", style: "margin-bottom:12px;" do
        strong "Incomplete product: not visible to customers. "
        span "This product has no active variant. Add at least one variant with a price and stock quantity before it can appear on the storefront."
      end
    end

    panel "Variants & Inventory" do
      table_for product.variants.active do
        column("SKU") { |v| link_to v.sku, admin_variant_path(v) }
        column :size
        column :color
        column("Price") { |v| "₹#{v.price}" }
        column("Cost Price") { |v| v.cost_price ? "₹#{v.cost_price}" : "-" }
        column("Physical") { |v| v.stock_quantity }
        column("Reserved") { |v| v.reserved_quantity }
        column("Available") { |v| v.available_quantity }
        column("Action") { |v| link_to "View / Adjust", admin_variant_path(v) }
      end
    end
  end

  after_save do |product|
    AuditLog.record!(
      action: product.previously_new_record? ? "product_created" : "product_updated",
      resource: product,
      actor: current_admin_user,
      after_data: product.saved_changes.except("updated_at")
    )
  end

  controller do
    def find_resource
      id = params[:id].to_s
      scoped_collection.find_by(slug: id) || scoped_collection.find(id)
    end
  end

  action_item :import, only: :index do
    link_to "Import CSV/XLSX", import_admin_products_path
  end

  collection_action :import, method: :get do
    render inline: <<-ERB
      <h3>Import Products</h3>
      <p>Columns: name, slug, sku, subcategory_slug, material, pieces_count, brand, is_featured, is_new, tax_rate, hsn_code. Optional: description, tax_category, tax_inclusive, active</p>
      <%= form_with url: do_import_admin_products_path, multipart: true, method: :post do |f| %>
        <%= f.file_field :file, required: true %>
        <%= f.submit 'Upload' %>
      <% end %>
    ERB
  end

  collection_action :do_import, method: :post do
    if params[:file].blank?
      redirect_to admin_products_path, alert: "Please attach a file." and return
    end
    result = Importers::ProductImporter.new(params[:file]).call
    notice = "Imported: #{result.results[:created]} created, #{result.results[:updated]} updated"
    if result.errors.any?
      redirect_to admin_products_path, alert: (notice + ". Errors: #{result.errors.first(5).join('; ')}")
    else
      redirect_to admin_products_path, notice: notice
    end
  end
end
