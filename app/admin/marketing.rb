ActiveAdmin.register RecommendationSection do
  menu parent: "Marketing & Discovery", priority: 1
  permit_params :key, :title, :enabled, :display_limit, :priority, :show_on_home

  index do
    column :key
    column :title
    column :enabled
    column :show_on_home
    column :display_limit
    column :priority
    actions
  end
end

ActiveAdmin.register AutomaticDiscount do
  menu parent: "Marketing & Discovery", priority: 2
  permit_params :name, :discount_type, :scope_type, :discount_value, :max_discount_amount,
                :min_order_amount, :buy_quantity, :get_quantity, :starts_at, :ends_at, :active, :priority,
                target_product_ids: [], target_category_ids: []

  index do
    column :name
    column :discount_type
    column :scope_type
    column("Targets") { |d| d.target_ids.presence&.join(", ") || "-" }
    column :discount_value
    column :min_order_amount
    column :active
    column :starts_at
    column :ends_at
    actions
  end

  form do |f|
    f.inputs "Automatic Discount" do
      f.input :name
      f.input :discount_type, as: :select, collection: AutomaticDiscount::DISCOUNT_TYPES
      f.input :scope_type, as: :select, collection: AutomaticDiscount::SCOPE_TYPES,
              hint: "all / flash_sale apply to the whole cart. product / category need a selection below."
      f.input :target_product_ids, as: :select, multiple: true, collection: Product.order(:name).pluck(:name, :id),
              label: "Products (when scope = product)"
      f.input :target_category_ids, as: :select, multiple: true, collection: Category.order(:name).pluck(:name, :id),
              label: "Categories (when scope = category)"
      f.input :discount_value
      f.input :max_discount_amount
      f.input :min_order_amount
      f.input :buy_quantity
      f.input :get_quantity
      f.input :priority
      f.input :starts_at, as: :datetime_picker
      f.input :ends_at, as: :datetime_picker
      f.input :active
    end
    f.actions
  end
end

ActiveAdmin.register MarketingCampaign do
  menu parent: "Marketing & Discovery", priority: 3
  permit_params :title, :slug, :campaign_type, :banner_title, :banner_subtitle, :cta_text, :cta_url,
                :starts_at, :ends_at, :active, :offer_id

  index do
    column :title
    column :campaign_type
    column :active
    column :impressions_count
    column :clicks_count
    column("Attributed Orders") { |c| c.attributed_orders.count }
    column("Attributed Revenue") { |c| "₹#{c.attributed_orders.sum(:total_amount).to_i}" }
    actions
  end
end

ActiveAdmin.register AbandonedCartEvent do
  menu parent: "Marketing & Discovery", priority: 4
  actions :index, :show

  includes :account, :cart, :recovered_order

  index do
    id_column
    column("Customer") { |e| e.account ? link_to(e.account.full_name, admin_account_path(e.account)) : "-" }
    column :cart_total
    column :items_count
    column :status do |e|
      status_tag e.status
    end
    column :reminded_at
    column :recovered_at
    column("Recovered Order") { |e| e.recovered_order ? link_to(e.recovered_order.order_number, admin_order_path(e.recovered_order)) : "-" }
    column :created_at
  end

  action_item :run_detection, only: :index do
    link_to "Run Abandoned Cart Detection", run_detection_admin_abandoned_cart_events_path, method: :post
  end

  collection_action :run_detection, method: :post do
    AbandonedCartDetectionJob.perform_now
    redirect_to admin_abandoned_cart_events_path, notice: "Abandoned cart detection completed."
  end
end

ActiveAdmin.register_page "Customer Segments" do
  menu parent: "Marketing & Discovery", priority: 5

  content title: "Customer Segmentation Analytics" do
    active_accounts = Account.where(deleted_at: nil, anonymized_at: nil, status: true)
    valid_orders_sql = "SELECT account_id, COUNT(*) AS cnt, COALESCE(SUM(total_amount),0) AS ltv, MAX(created_at) AS last_at FROM orders WHERE status <> 'cancelled' GROUP BY account_id"

    new_customers = active_accounts.where("accounts.created_at >= ?", 30.days.ago).limit(50)
    returning_ids = Order.where.not(status: "cancelled").group(:account_id).having("COUNT(*) > 1").pluck(:account_id)
    high_value_ids = Order.where.not(status: "cancelled").group(:account_id).having("SUM(total_amount) >= 10000").pluck(:account_id)
    inactive_customers = active_accounts.where("last_order_at IS NOT NULL AND last_order_at < ?", 60.days.ago).limit(50)
    abandoned_ids = AbandonedCartEvent.where(status: %w[detected reminded]).distinct.pluck(:account_id)
    recent_purchasers = active_accounts.where("last_order_at >= ?", 14.days.ago).limit(50)

    columns do
      column { panel("New Customers (30d)") { h2 new_customers.size } }
      column { panel("Returning Customers") { h2 returning_ids.size } }
      column { panel("High-Value (CLV >= ₹10k)") { h2 high_value_ids.size } }
      column { panel("Inactive (60d+)") { h2 inactive_customers.size } }
      column { panel("Recent Purchasers (14d)") { h2 recent_purchasers.size } }
      column { panel("Abandoned Carts") { h2 abandoned_ids.size } }
    end

    panel "High-Value & Returning Customers" do
      table_for active_accounts.where(id: (high_value_ids + returning_ids).uniq).limit(30) do
        column("Customer") { |a| link_to a.full_name, admin_account_path(a) }
        column :email
        column("Orders") { |a| a.orders.where.not(status: "cancelled").count }
        column("CLV") { |a| "₹#{number_with_delimiter(a.orders.where.not(status: 'cancelled').sum(:total_amount).to_i)}" }
        column :last_order_at
      end
    end
  end
end
