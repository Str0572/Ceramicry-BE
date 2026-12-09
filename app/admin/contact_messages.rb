ActiveAdmin.register ContactMessage do
  actions :index, :show, :edit, :update, :destroy
  permit_params :status

  index do
    selectable_column
    id_column
    column :name
    column :email
    column :phone
    column :inquiry_type
    column :subject
    column :status do |msg|
      status_tag msg.status, class: msg.status == "resolved" ? "confirmed" : "pending"
    end
    column :created_at
    actions
  end

  filter :name
  filter :email
  filter :inquiry_type, as: :select, collection: -> { ContactMessage::INQUIRY_TYPES }
  filter :status, as: :select, collection: -> { ContactMessage::STATUSES }
  filter :created_at

  form do |f|
    f.inputs "Inquiry Status" do
      f.input :status, as: :select, collection: ContactMessage::STATUSES
    end
    f.actions
  end
end
