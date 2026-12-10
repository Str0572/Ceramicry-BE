class CreateOrderItems < ActiveRecord::Migration[8.0]
  def change
    create_table :order_items do |t|
      t.references :order, null: false, foreign_key: true
      t.references :product, null: false, foreign_key: true
      t.references :variant, null: true, foreign_key: true
      t.integer :quantity, null: false, default: 1
      t.integer :cancelled_quantity, default: 0, null: false
      t.integer :returned_quantity, default: 0, null: false
      t.string :status, default: "active", null: false
      t.decimal :unit_price, precision: 10, scale: 2, null: false
      t.decimal :unit_cost, precision: 10, scale: 2
      t.decimal :total_price, precision: 10, scale: 2, null: false
      t.string :product_name
      t.string :variant_details
      t.string :hsn_code
      t.boolean :tax_inclusive, default: false, null: false
      t.decimal :tax_amount, precision: 10, scale: 2, default: 0.0, null: false
      t.decimal :cgst_amount, precision: 10, scale: 2, default: 0.0, null: false
      t.decimal :sgst_amount, precision: 10, scale: 2, default: 0.0, null: false
      t.decimal :igst_amount, precision: 10, scale: 2, default: 0.0, null: false
      t.decimal :tax_rate, precision: 5, scale: 2, default: 0.0, null: false

      t.timestamps
    end

    add_index :order_items, [ :order_id, :product_id, :variant_id ], unique: true, name: "index_order_items_on_order_product_variant"
    add_check_constraint :order_items, "quantity > 0", name: "check_order_items_quantity_positive"
  end
end
