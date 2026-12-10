ActiveAdmin.register Variant do
  permit_params :sku, :barcode, :size, :color, :price, :original_price, :cost_price, :discount_percentage,
                :stock_quantity, :low_stock_threshold, :reorder_threshold,
                :product_id, :length, :breadth, :height, :weight,
                product_images: []

  includes :product, product_images_attachments: :blob

  scope :active, default: true
  scope :in_stock
  scope :low_stock
  scope :out_of_stock

  index do
    selectable_column
    id_column
    column :sku
    column :barcode
    column("Product") { |v| v.product ? link_to(v.product.name, admin_product_path(v.product)) : "-" }
    column :size
    column :color
    column("Price") { |v| "₹#{v.price}" }
    column("Physical") { |v| v.stock_quantity }
    column("Reserved") { |v| v.reserved_quantity }
    column("Available") do |v|
      avail = v.available_quantity
      color = avail.zero? ? "#c62828" : (avail <= v.low_stock_threshold ? "#ed6c02" : "#2e7d32")
      span avail, style: "font-weight: bold; color: #{color};"
    end
    column("Status") { |v| status_tag v.stock_status }
    actions
  end

  filter :sku
  filter :barcode
  filter :size
  filter :color
  filter :stock_quantity
  filter :price
  filter :product_id, as: :select, collection: -> { Product.active.order(:name).pluck(:name, :id) }

  form do |f|
    f.inputs "Variant Details" do
      f.input :product_id, as: :select, collection: Product.active.order(:name).pluck(:name, :id)
      f.input :sku
      f.input :barcode
      f.input :size
      f.input :color
      f.input :price
      f.input :original_price
      f.input :cost_price, hint: "Optional unit cost for COGS & inventory valuation"
      f.input :stock_quantity
      f.input :low_stock_threshold
      f.input :reorder_threshold
      f.input :weight, min: 0.001, step: 0.001, hint: "Weight in kg (for Shiprocket)"
      f.input :length, min: 0.1, step: 0.1, hint: "cm"
      f.input :breadth, min: 0.1, step: 0.1, hint: "cm"
      f.input :height, min: 0.1, step: 0.1, hint: "cm"
      if f.object.product_images.attached?
        f.object.product_images.each do |img|
          span style: "display:inline-block; margin: 6px;" do
            image_tag(url_for(img), size: "90x90") +
              link_to("Remove", remove_image_admin_variant_path(image_id: img.id, id: f.object.id),
                method: :delete, data: { confirm: "Remove this image?" })
          end
        end
      end
      f.input :product_images, as: :file, input_html: { multiple: true, accept: "image/jpeg,image/png,image/webp" }
    end
    f.actions
  end

  show do
    attributes_table do
      row :sku
      row :barcode
      row("Product") { |v| v.product ? link_to(v.product.name, admin_product_path(v.product)) : "-" }
      row :size
      row :color
      row :price
      row :original_price
      row :cost_price
      row :discount_percentage
      row :stock_quantity
      row :reserved_quantity
      row("Available Stock", &:available_quantity)
      row :low_stock_threshold
      row :reorder_threshold
      row("Stock Status", &:stock_status)
      row :weight
      row :length
      row :breadth
      row :height
      row :product_images do |v|
        if v.product_images.attached?
          v.product_images.map { |img| image_tag url_for(img), size: "80x80" }.join(" ").html_safe
        end
      end
    end

    panel "Manual Stock Adjustment (Requires Reason)" do
      render inline: <<-ERB
        <%= form_with url: adjust_stock_admin_variant_path(resource), method: :post do |f| %>
          <div style="display: flex; gap: 10px; align-items: center; flex-wrap: wrap;">
            <%= select_tag :movement_type, options_for_select([
              ['Add Stock (+)', 'stock_added'],
              ['Reduce Stock (-)', 'stock_reduced'],
              ['Mark Damaged (-)', 'damaged'],
              ['Mark Defective (-)', 'defective'],
              ['Manual Adjustment (+/-)', 'manual_adjustment']
            ]) %>
            <%= number_field_tag :quantity, nil, placeholder: "Quantity (use negative for reduce)", required: true %>
            <%= text_field_tag :reason, nil, placeholder: "Mandatory audit reason", required: true, style: "min-width: 260px;" %>
            <%= f.submit "Apply Stock Adjustment" %>
          </div>
        <% end %>
      ERB
    end

    panel "Recent Stock Movements" do
      table_for resource.stock_movements.recent.limit(20) do
        column :movement_type
        column :quantity_change
        column :previous_stock
        column :new_stock
        column :reason
        column("Actor", &:actor_name)
        column :created_at
      end
    end
  end

  member_action :adjust_stock, method: :post do
    qty = params[:quantity].to_i
    mtype = params[:movement_type].to_s
    delta = %w[stock_reduced damaged defective].include?(mtype) ? -qty.abs : qty
    InventoryService.adjust_stock!(
      variant: resource,
      delta: delta,
      movement_type: mtype,
      reason: params[:reason],
      actor: current_admin_user
    )
    redirect_to resource_path, notice: "Stock adjusted and recorded in audit log."
  rescue => e
    redirect_to resource_path, alert: e.message
  end

  after_save do |variant|
    if variant.saved_change_to_price?
      AuditLog.record!(
        action: "variant_price_changed",
        resource: variant,
        actor: current_admin_user,
        before_data: { price: variant.saved_change_to_price[0] },
        after_data: { price: variant.saved_change_to_price[1] }
      )
    end
  end

  action_item :import, only: :index do
    link_to "Import CSV/XLSX", import_admin_variants_path
  end

  collection_action :import, method: :get do
    render inline: <<-ERB
      <h3>Import Variants</h3>
      <p>Columns: product_sku, sku, size, color, price, original_price, discount_percentage, stock_quantity</p>
      <%= form_with url: do_import_admin_variants_path, multipart: true, method: :post do |f| %>
        <%= f.file_field :file, required: true %>
        <%= f.submit 'Upload' %>
      <% end %>
    ERB
  end

  collection_action :do_import, method: :post do
    if params[:file].blank?
      redirect_to admin_variants_path, alert: "Please attach a file." and return
    end
    result = Importers::VariantImporter.new(params[:file]).call
    notice = "Imported: #{result.results[:created]} created, #{result.results[:updated]} updated"
    if result.errors.any?
      redirect_to admin_variants_path, alert: (notice + ". Errors: #{result.errors.first(5).join('; ')}")
    else
      redirect_to admin_variants_path, notice: notice
    end
  end

  member_action :remove_image, method: :delete do
    variant = Variant.find(params[:id])
    image = variant.product_images.attachments.find(params[:image_id])
    image.purge
    redirect_to edit_admin_variant_path(variant), notice: "Image removed"
  end
end
