ActiveAdmin.register AdminUser do
  menu parent: "Security & Compliance", priority: 7
  permit_params :email, :password, :password_confirmation

  index do
    selectable_column
    id_column
    column :email
    column :last_login_ip
    column :last_login_at
    column :failed_attempts
    column :locked_until
    column :created_at
    actions
  end

  filter :email
  filter :last_login_at
  filter :created_at

  form do |f|
    f.inputs "Admin Account" do
      f.input :email
      f.input :password
      f.input :password_confirmation
    end
    f.actions
  end

  show do
    attributes_table do
      row :email
      row :last_login_ip
      row :last_login_at
      row :failed_attempts
      row :locked_until
      row :created_at
    end

    panel "Login History" do
      table_for resource.admin_login_histories.recent.limit(20) do
        column :status
        column :ip_address
        column :suspicious
        column :failure_reason
        column :logged_in_at
      end
    end
  end
end
