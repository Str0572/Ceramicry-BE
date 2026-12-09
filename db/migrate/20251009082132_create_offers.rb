class CreateOffers < ActiveRecord::Migration[8.0]
  def change
    create_table :offers do |t|
      t.string :code, null: false
      t.decimal :discount, precision: 10, scale: 2, null: false
      t.decimal :min_order, precision: 10, scale: 2, default: 0.0
      t.decimal :max_discount_amount, precision: 10, scale: 2
      t.text :description
      t.boolean :active, default: true
      t.datetime :starts_at
      t.datetime :expires_at
      t.integer :usage_limit, default: 0
      t.integer :per_customer_limit, default: 1, null: false
      t.boolean :first_order_only, default: false, null: false
      t.boolean :stackable, default: false, null: false
      t.string :discount_type, default: "percentage", null: false
      t.jsonb :applicable_product_ids, default: [], null: false
      t.jsonb :applicable_category_ids, default: [], null: false
      t.jsonb :eligible_account_ids, default: [], null: false

      t.timestamps
    end

    add_index :offers, :code, unique: true
  end
end
