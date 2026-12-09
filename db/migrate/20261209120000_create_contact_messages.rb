class CreateContactMessages < ActiveRecord::Migration[8.0]
  def change
    create_table :contact_messages do |t|
      t.string :name, null: false
      t.string :email, null: false
      t.string :phone
      t.string :inquiry_type, default: "general", null: false
      t.string :subject, null: false
      t.text :message, null: false
      t.string :status, default: "new", null: false
      t.timestamps
    end

    add_index :contact_messages, :status
    add_index :contact_messages, :created_at
  end
end
