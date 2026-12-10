class CreateDiscoverySupportNotificationsAndPincodes < ActiveRecord::Migration[8.0]
  def change
    create_table :recently_viewed_products do |t|
      t.references :account, foreign_key: true
      t.string :guest_token
      t.references :product, null: false, foreign_key: true
      t.datetime :viewed_at, null: false
      t.timestamps
    end
    add_index :recently_viewed_products, [ :account_id, :product_id ], unique: true, where: "account_id IS NOT NULL", name: "idx_recently_viewed_account_product"
    add_index :recently_viewed_products, [ :guest_token, :product_id ], unique: true, where: "guest_token IS NOT NULL", name: "idx_recently_viewed_guest_product"
    add_index :recently_viewed_products, :viewed_at

    create_table :recommendation_sections do |t|
      t.string :key, null: false
      t.string :title, null: false
      t.boolean :enabled, default: true, null: false
      t.integer :display_limit, default: 8, null: false
      t.integer :priority, default: 1, null: false
      t.boolean :show_on_home, default: true, null: false
      t.jsonb :manual_product_ids, default: [], null: false
      t.timestamps
    end
    add_index :recommendation_sections, :key, unique: true

    create_table :support_tickets do |t|
      t.string :ticket_number, null: false
      t.references :account, null: false, foreign_key: true
      t.references :order, foreign_key: true
      t.references :assigned_admin, foreign_key: { to_table: :admin_users }
      t.string :category, null: false
      t.string :subject, null: false
      t.text :description, null: false
      t.string :status, default: "open", null: false
      t.string :priority, default: "normal", null: false
      t.datetime :first_responded_at
      t.datetime :resolved_at
      t.datetime :closed_at
      t.integer :reopened_count, default: 0, null: false
      t.timestamps
    end
    add_index :support_tickets, :ticket_number, unique: true
    add_index :support_tickets, :status
    add_index :support_tickets, :priority
    add_index :support_tickets, :category

    create_table :support_ticket_messages do |t|
      t.references :support_ticket, null: false, foreign_key: true
      t.string :sender_type, null: false
      t.bigint :sender_id, null: false
      t.text :body, null: false
      t.boolean :internal_note, default: false, null: false
      t.timestamps
    end
    add_index :support_ticket_messages, [ :sender_type, :sender_id ]
    add_index :support_ticket_messages, [ :support_ticket_id, :created_at ]

    create_table :notifications do |t|
      t.references :account, null: false, foreign_key: true
      t.string :event_type, null: false
      t.string :title, null: false
      t.text :message, null: false
      t.string :action_url
      t.string :notifiable_type
      t.bigint :notifiable_id
      t.jsonb :metadata, default: {}, null: false
      t.datetime :read_at
      t.string :idempotency_key
      t.timestamps
    end
    add_index :notifications, [ :account_id, :read_at, :created_at ], name: "idx_notifications_account_read_created"
    add_index :notifications, [ :notifiable_type, :notifiable_id ]
    add_index :notifications, :idempotency_key, unique: true, where: "idempotency_key IS NOT NULL"

    create_table :notification_preferences do |t|
      t.references :account, null: false, foreign_key: true, index: { unique: true }
      t.boolean :in_app_enabled, default: true, null: false
      t.boolean :email_enabled, default: true, null: false
      t.boolean :push_enabled, default: true, null: false
      t.boolean :order_updates, default: true, null: false
      t.boolean :payment_updates, default: true, null: false
      t.boolean :delivery_updates, default: true, null: false
      t.boolean :support_updates, default: true, null: false
      t.boolean :promotional_opt_in, default: false, null: false
      t.timestamps
    end

    create_table :notification_templates do |t|
      t.string :event_type, null: false
      t.string :title_template, null: false
      t.text :body_template, null: false
      t.boolean :in_app_enabled, default: true, null: false
      t.boolean :email_enabled, default: true, null: false
      t.boolean :push_enabled, default: false, null: false
      t.boolean :is_promotional, default: false, null: false
      t.timestamps
    end
    add_index :notification_templates, :event_type, unique: true

    create_table :notification_delivery_logs do |t|
      t.references :notification, foreign_key: true
      t.references :account, foreign_key: true
      t.string :channel, null: false
      t.string :event_type, null: false
      t.string :recipient
      t.string :status, default: "queued", null: false
      t.integer :attempts, default: 0, null: false
      t.text :error_message
      t.string :idempotency_key
      t.datetime :sent_at
      t.timestamps
    end
    add_index :notification_delivery_logs, :status
    add_index :notification_delivery_logs, :channel
    add_index :notification_delivery_logs, :idempotency_key, unique: true, where: "idempotency_key IS NOT NULL"

    create_table :serviceable_pincodes do |t|
      t.string :pincode, null: false
      t.string :city
      t.string :state
      t.boolean :serviceable, default: true, null: false
      t.boolean :cod_available, default: true, null: false
      t.string :courier_name
      t.integer :min_delivery_days, default: 3, null: false
      t.integer :max_delivery_days, default: 6, null: false
      t.decimal :shipping_charge_override, precision: 10, scale: 2
      t.datetime :last_synced_at
      t.timestamps
    end
    add_index :serviceable_pincodes, :pincode, unique: true
    add_index :serviceable_pincodes, [ :serviceable, :cod_available ]
  end
end
