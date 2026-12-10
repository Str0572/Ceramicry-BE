ActiveAdmin.register Account do
  actions :index, :show, :edit, :update, :destroy
  permit_params :full_name, :mobile, :status

  includes :orders

  index do
    selectable_column
    id_column
    column :full_name
    column :email
    column :mobile
    column("Orders") { |a| a.orders.size }
    column("Lifetime Value") { |a| "₹#{number_with_delimiter(a.orders.reject { |o| o.status == 'cancelled' }.sum(&:total_amount).to_i)}" }
    column :last_order_at
    column :status do |a|
      status_tag(a.status? ? "Active" : "Disabled", class: a.status? ? "confirmed" : "cancelled")
    end
    column :created_at
    actions
  end

  filter :full_name
  filter :email
  filter :mobile
  filter :status

  form do |f|
    f.inputs "Customer Account" do
      f.input :full_name
      f.input :mobile
      f.input :status, label: "Active (uncheck to disable login)"
    end
    f.actions
  end

  after_update do |account|
    account.revoke_all_tokens! unless account.status?
    AuditLog.record!(action: "account_updated", resource: account, actor: current_admin_user, after_data: account.saved_changes.except("updated_at"))
  end

  show do
    valid_orders = account.orders.where.not(status: "cancelled")
    total_spent = valid_orders.sum(:total_amount).to_d
    order_count = valid_orders.count
    months_active = [ ((Time.current - account.created_at) / 30.days).ceil, 1 ].max
    avg_freq_per_month = (order_count.to_f / months_active).round(2)

    attributes_table do
      row :full_name
      row :email
      row :mobile
      row :status
      row("Total Valid Orders") { order_count }
      row("Customer Lifetime Value (CLV)") { "₹#{number_with_delimiter(total_spent.round(0))}" }
      row("Average Order Value") { order_count.positive? ? "₹#{number_with_delimiter((total_spent / order_count).round(0))}" : "₹0" }
      row("Average Purchase Frequency") { "#{avg_freq_per_month} orders/month" }
      row :last_order_at
      row :anonymized_at
      row :created_at
    end

    panel "Customer Orders" do
      table_for account.orders.recent.limit(20) do
        column("Order") { |o| link_to o.order_number, admin_order_path(o) }
        column("Status") { |o| status_tag o.status, class: o.status }
        column("Total") { |o| "₹#{o.total_amount}" }
        column :created_at
      end
    end
  end
end
