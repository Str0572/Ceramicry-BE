class CreateProducts < ActiveRecord::Migration[8.0]
  def change
    create_table :products do |t|
      t.string :name, null: false
      t.string :slug, null: false
      t.string :sku, null: false
      t.text :description
      t.text :features
      t.string :material, null: false
      t.integer :pieces_count, null: false
      t.string :brand
      t.boolean :is_featured, default: false
      t.boolean :is_new, default: false
      t.integer :views_count, default: 0
      t.references :subcategory, null: false, foreign_key: true
      t.decimal :tax_rate, precision: 5, scale: 2, default: 0.0, null: false
      t.boolean :active, default: true, null: false
      t.string :hsn_code, default: "69111010", null: false
      t.string :tax_category, default: "gst_standard", null: false
      t.boolean :tax_inclusive, default: false, null: false
      t.integer :processing_days, default: 1, null: false
      t.jsonb :tags, default: [], null: false
      t.datetime :deleted_at

      t.timestamps
    end

    add_index :products, :slug, unique: true
    add_index :products, :sku, unique: true
    add_index :products, :is_featured
    add_index :products, :deleted_at
    add_index :products, :active
    add_index :products, :hsn_code
    add_index :products, :name, using: :gin, opclass: :gin_trgm_ops, name: "index_products_on_name_trgm"
    add_index :products, :brand, using: :gin, opclass: :gin_trgm_ops, name: "index_products_on_brand_trgm"
    add_index :products, :material, using: :gin, opclass: :gin_trgm_ops, name: "index_products_on_material_trgm"
    add_index :products, :sku, using: :gin, opclass: :gin_trgm_ops, name: "index_products_on_sku_trgm"

    reversible do |dir|
      dir.up do
        execute <<~SQL
          CREATE INDEX index_products_on_search_vector ON products
          USING gin (
            to_tsvector(
              'english',
              coalesce(name, '') || ' ' || coalesce(brand, '') || ' ' || coalesce(material, '') || ' ' || coalesce(sku, '') || ' ' || coalesce(description, '')
            )
          );
        SQL
      end

      dir.down do
        execute "DROP INDEX IF EXISTS index_products_on_search_vector;"
      end
    end
  end
end
