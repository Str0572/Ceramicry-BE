class CreateVariants < ActiveRecord::Migration[8.0]
  def change
    create_table :variants do |t|
      t.references :product, null: false, foreign_key: true
      t.string :sku, null: false
      t.string :barcode
      t.string :size
      t.string :color
      t.decimal :price, precision: 10, scale: 2, null: false
      t.decimal :original_price, precision: 10, scale: 2
      t.decimal :cost_price, precision: 10, scale: 2
      t.integer :discount_percentage, default: 0
      t.integer :stock_quantity, default: 0, null: false
      t.integer :reserved_quantity, default: 0, null: false
      t.integer :low_stock_threshold, default: 5, null: false
      t.integer :reorder_threshold, default: 10, null: false
      t.decimal :length
      t.decimal :breadth
      t.decimal :height
      t.decimal :weight
      t.datetime :deleted_at

      t.timestamps
    end

    add_index :variants, :sku, unique: true
    add_index :variants, :deleted_at
    add_index :variants, :barcode, unique: true, where: "barcode IS NOT NULL AND barcode <> ''"
    add_check_constraint :variants, "price >= 0", name: "check_variants_price_non_negative"
    add_check_constraint :variants, "stock_quantity >= 0", name: "check_variants_stock_non_negative"
    add_check_constraint :variants, "reserved_quantity >= 0", name: "check_variants_reserved_non_negative"
    add_check_constraint :variants, "stock_quantity >= reserved_quantity", name: "check_variants_stock_gte_reserved"
  end
end
