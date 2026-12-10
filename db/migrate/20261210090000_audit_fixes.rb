class AuditFixes < ActiveRecord::Migration[8.0]
  def up
    # --- Accounts: email verification + login lockout ---
    add_column :accounts, :email_verified_at, :datetime
    add_column :accounts, :email_verification_otp, :string
    add_column :accounts, :email_verification_sent_at, :datetime
    add_column :accounts, :email_verification_attempts, :integer, default: 0, null: false
    add_column :accounts, :failed_login_attempts, :integer, default: 0, null: false
    add_column :accounts, :login_locked_until, :datetime
    # Existing customers are treated as verified so nobody is blocked at checkout after deploy.
    execute "UPDATE accounts SET email_verified_at = created_at WHERE email_verified_at IS NULL"

    # --- Addresses: B2B GSTIN + normalised GST state code ---
    add_column :addresses, :gstin, :string
    add_column :addresses, :company_name, :string
    add_column :addresses, :state_code, :string, limit: 2

    # --- Orders: GST-correct amounts, B2B buyer, checkout idempotency ---
    add_column :orders, :taxable_amount, :decimal, precision: 10, scale: 2, default: 0, null: false
    add_column :orders, :shipping_taxable_value, :decimal, precision: 10, scale: 2, default: 0, null: false
    add_column :orders, :shipping_tax_amount, :decimal, precision: 10, scale: 2, default: 0, null: false
    add_column :orders, :shipping_tax_rate, :decimal, precision: 5, scale: 2, default: 0, null: false
    add_column :orders, :place_of_supply_code, :string, limit: 2
    add_column :orders, :buyer_gstin, :string
    add_column :orders, :buyer_legal_name, :string
    add_column :orders, :checkout_idempotency_key, :string
    add_column :orders, :cart_signature, :string
    execute "UPDATE orders SET taxable_amount = GREATEST(total_amount - tax_amount, 0)"
    add_index :orders, [ :account_id, :checkout_idempotency_key ], unique: true,
              where: "checkout_idempotency_key IS NOT NULL", name: "index_orders_on_account_and_idempotency_key"

    # --- Order items: discount allocation and the amount actually paid per line ---
    add_column :order_items, :discount_amount, :decimal, precision: 10, scale: 2, default: 0, null: false
    add_column :order_items, :taxable_value, :decimal, precision: 10, scale: 2, default: 0, null: false
    add_column :order_items, :paid_amount, :decimal, precision: 10, scale: 2, default: 0, null: false
    # Backfill legacy rows: before this fix tax was charged on the undiscounted value.
    execute <<~SQL
      UPDATE order_items
      SET taxable_value = CASE WHEN tax_inclusive THEN total_price - tax_amount ELSE total_price END,
          paid_amount   = CASE WHEN tax_inclusive THEN total_price ELSE total_price + tax_amount END
      WHERE paid_amount = 0
    SQL

    # --- Cart: coupon stored on the server ---
    add_column :carts, :offer_code, :string

    # --- Offers: public listing flag + usage counter cache ---
    add_column :offers, :is_public, :boolean, default: true, null: false
    add_column :offers, :offer_usages_count, :integer, default: 0, null: false
    execute "UPDATE offers SET is_public = FALSE WHERE jsonb_array_length(eligible_account_ids) > 0"
    execute <<~SQL
      UPDATE offers SET offer_usages_count = sub.cnt
      FROM (SELECT offer_id, COUNT(*) AS cnt FROM offer_usages GROUP BY offer_id) sub
      WHERE offers.id = sub.offer_id
    SQL

    # --- Products: cached rating + generated search vector ---
    add_column :products, :rating_average, :decimal, precision: 3, scale: 2, default: 0, null: false
    add_column :products, :reviews_count, :integer, default: 0, null: false
    execute <<~SQL
      UPDATE products SET rating_average = COALESCE(sub.avg, 0), reviews_count = COALESCE(sub.cnt, 0)
      FROM (SELECT product_id, ROUND(AVG(rating)::numeric, 2) AS avg, COUNT(*) AS cnt
            FROM reviews WHERE hidden = FALSE GROUP BY product_id) sub
      WHERE products.id = sub.product_id
    SQL
    execute <<~SQL
      ALTER TABLE products ADD COLUMN search_vector tsvector GENERATED ALWAYS AS (
        setweight(to_tsvector('simple', coalesce(name, '')), 'A') ||
        setweight(to_tsvector('simple', coalesce(brand, '') || ' ' || coalesce(material, '') || ' ' || coalesce(sku, '')), 'B') ||
        setweight(to_tsvector('english', coalesce(description, '')), 'C')
      ) STORED
    SQL
    add_index :products, :search_vector, using: :gin, name: "index_products_on_generated_search_vector"
    remove_index :products, name: "index_products_on_search_vector", if_exists: true
    add_index :products, [ :active, :deleted_at, :is_featured, :created_at ], name: "index_products_on_listing"

    create_table :product_slug_redirects do |t|
      t.references :product, null: false, foreign_key: true
      t.string :old_slug, null: false
      t.timestamps
    end
    add_index :product_slug_redirects, :old_slug, unique: true

    # --- Newsletter: double opt-in + unsubscribe ---
    add_column :subscribes, :confirmation_token, :string
    add_column :subscribes, :confirmation_sent_at, :datetime
    add_column :subscribes, :confirmed_at, :datetime
    add_column :subscribes, :unsubscribe_token, :string
    add_column :subscribes, :unsubscribed_at, :datetime
    add_index :subscribes, :confirmation_token, unique: true
    add_index :subscribes, :unsubscribe_token, unique: true
    # Existing subscribers already opted in under the old flow.
    execute "UPDATE subscribes SET confirmed_at = created_at, unsubscribe_token = md5(random()::text || id::text) WHERE confirmed_at IS NULL"

    add_index :reviews, [ :product_id, :hidden, :created_at ], name: "index_reviews_on_product_visible_recent"
  end

  def down
    remove_index :reviews, name: "index_reviews_on_product_visible_recent"
    remove_columns :subscribes, :confirmation_token, :confirmation_sent_at, :confirmed_at, :unsubscribe_token, :unsubscribed_at
    drop_table :product_slug_redirects
    remove_index :products, name: "index_products_on_listing"
    remove_index :products, name: "index_products_on_generated_search_vector"
    remove_column :products, :search_vector
    remove_columns :products, :rating_average, :reviews_count
    remove_columns :offers, :is_public, :offer_usages_count
    remove_column :carts, :offer_code
    remove_columns :order_items, :discount_amount, :taxable_value, :paid_amount
    remove_index :orders, name: "index_orders_on_account_and_idempotency_key"
    remove_columns :orders, :taxable_amount, :shipping_taxable_value, :shipping_tax_amount, :shipping_tax_rate,
                   :place_of_supply_code, :buyer_gstin, :buyer_legal_name, :checkout_idempotency_key, :cart_signature
    remove_columns :addresses, :gstin, :company_name, :state_code
    remove_columns :accounts, :email_verified_at, :email_verification_otp, :email_verification_sent_at,
                   :email_verification_attempts, :failed_login_attempts, :login_locked_until
  end
end
