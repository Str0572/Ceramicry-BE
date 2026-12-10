class CreateMarketingSecurityAndComplianceTables < ActiveRecord::Migration[8.0]
  def change
    create_table :refresh_tokens do |t|
      t.references :tokenable, polymorphic: true, null: false
      t.string :token_digest, null: false
      t.string :replaced_by_digest
      t.datetime :expires_at, null: false
      t.datetime :revoked_at
      t.string :ip_address
      t.string :user_agent
      t.timestamps
    end
    add_index :refresh_tokens, :token_digest, unique: true
    add_index :refresh_tokens, [ :tokenable_type, :tokenable_id, :revoked_at ], name: "index_refresh_tokens_on_owner_and_revoked"
    add_index :refresh_tokens, :expires_at

    create_table :automatic_discounts do |t|
      t.string :name, null: false
      t.string :discount_type, default: "percentage", null: false
      t.string :scope_type, default: "all", null: false
      t.decimal :discount_value, precision: 10, scale: 2, default: 0.0, null: false
      t.decimal :max_discount_amount, precision: 10, scale: 2
      t.decimal :min_order_amount, precision: 10, scale: 2, default: 0.0, null: false
      t.integer :buy_quantity
      t.integer :get_quantity
      t.jsonb :target_ids, default: [], null: false
      t.datetime :starts_at
      t.datetime :ends_at
      t.boolean :active, default: true, null: false
      t.integer :priority, default: 1, null: false
      t.timestamps
    end
    add_index :automatic_discounts, [ :active, :starts_at, :ends_at ]

    create_table :marketing_campaigns do |t|
      t.string :title, null: false
      t.string :slug, null: false
      t.string :campaign_type, default: "banner", null: false
      t.string :banner_title
      t.text :banner_subtitle
      t.string :cta_text
      t.string :cta_url
      t.datetime :starts_at
      t.datetime :ends_at
      t.boolean :active, default: true, null: false
      t.jsonb :target_product_ids, default: [], null: false
      t.jsonb :target_category_ids, default: [], null: false
      t.references :offer, foreign_key: true
      t.integer :impressions_count, default: 0, null: false
      t.integer :clicks_count, default: 0, null: false
      t.timestamps
    end
    add_index :marketing_campaigns, :slug, unique: true
    add_index :marketing_campaigns, [ :active, :starts_at, :ends_at ]

    create_table :abandoned_cart_events do |t|
      t.references :cart, null: false, foreign_key: true
      t.references :account, null: false, foreign_key: true
      t.string :recovery_token, null: false
      t.decimal :cart_total, precision: 10, scale: 2, default: 0.0, null: false
      t.integer :items_count, default: 0, null: false
      t.string :status, default: "detected", null: false
      t.datetime :reminded_at
      t.string :reminder_channel
      t.datetime :recovered_at
      t.references :recovered_order, foreign_key: { to_table: :orders }
      t.timestamps
    end
    add_index :abandoned_cart_events, :recovery_token, unique: true
    add_index :abandoned_cart_events, [ :account_id, :status ]

    create_table :admin_login_histories do |t|
      t.references :admin_user, foreign_key: true
      t.string :email, null: false
      t.string :ip_address
      t.string :user_agent
      t.string :status, null: false
      t.boolean :suspicious, default: false, null: false
      t.string :failure_reason
      t.datetime :logged_in_at, null: false
      t.timestamps
    end
    add_index :admin_login_histories, [ :admin_user_id, :logged_in_at ]
    add_index :admin_login_histories, :suspicious

    create_table :audit_logs do |t|
      t.string :actor_type
      t.bigint :actor_id
      t.string :actor_label
      t.string :action, null: false
      t.string :resource_type, null: false
      t.string :resource_id
      t.jsonb :before_data, default: {}, null: false
      t.jsonb :after_data, default: {}, null: false
      t.string :ip_address
      t.string :request_id
      t.datetime :created_at, null: false
    end
    add_index :audit_logs, [ :resource_type, :resource_id ]
    add_index :audit_logs, [ :actor_type, :actor_id ]
    add_index :audit_logs, :created_at
  end
end
