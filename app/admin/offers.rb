ActiveAdmin.register Offer do
  permit_params :code, :discount, :discount_type, :min_order, :max_discount_amount, :description,
                :active, :starts_at, :expires_at, :usage_limit, :per_customer_limit,
                :first_order_only, :stackable, :is_public, :eligible_account_ids_csv,
                applicable_product_ids: [], applicable_category_ids: []

  index do
    selectable_column
    id_column
    column :code
    column :discount
    column :discount_type
    column :max_discount_amount
    column :min_order
    column :per_customer_limit
    column :first_order_only
    column("Used", &:offer_usages_count)
    column :is_public
    column :expires_at
    column :active
    actions
  end

  form do |f|
    f.inputs "Offer Details" do
      f.input :code
      f.input :is_public, hint: "Show this code in the storefront coupon list. Untick for private/targeted codes."
      f.input :discount
      f.input :discount_type, as: :select, collection: Offer.discount_types.keys
      f.input :max_discount_amount, min: 0.01, step: 0.01, hint: "Optional cap on discount amount"
      f.input :min_order
      f.input :description
      f.input :usage_limit, hint: "0 means unlimited total uses"
      f.input :per_customer_limit, hint: "Max uses per customer"
      f.input :first_order_only
      f.input :stackable
      f.input :applicable_product_ids, as: :select, multiple: true, collection: Product.order(:name).pluck(:name, :id),
              hint: "Leave empty to apply to every product. Pick products to limit the coupon to them."
      f.input :applicable_category_ids, as: :select, multiple: true, collection: Category.order(:name).pluck(:name, :id),
              hint: "Leave empty to apply to every category."
      f.input :eligible_account_ids_csv, label: "Only these customer IDs", hint: "Optional, comma separated account IDs. Empty means everyone (subject to Public)."
      f.input :starts_at, as: :datetime_picker
      f.input :expires_at, as: :datetime_picker
      f.input :active
    end
    f.actions
  end

  show do
    attributes_table do
      row :code
      row :discount
      row :discount_type
      row :max_discount_amount
      row :min_order
      row :description
      row :usage_limit
      row :per_customer_limit
      row :first_order_only
      row :stackable
      row("Applies to products") { |o| o.applicable_product_ids.presence ? Product.where(id: o.applicable_product_ids).pluck(:name).join(", ") : "All" }
      row("Applies to categories") { |o| o.applicable_category_ids.presence ? Category.where(id: o.applicable_category_ids).pluck(:name).join(", ") : "All" }
      row("Only customers") { |o| o.eligible_account_ids.presence ? o.eligible_account_ids.join(", ") : "Everyone" }
      row :starts_at
      row :expires_at
      row :active
      row("Used") { |offer| offer.offer_usages.size }
      row("Used By") { |offer| offer.accounts.pluck(:full_name).uniq.join(", ") }
    end
  end

  after_save do |offer|
    AuditLog.record!(action: "offer_saved", resource: offer, actor: current_admin_user, after_data: offer.saved_changes.except("updated_at"))
  end
end
