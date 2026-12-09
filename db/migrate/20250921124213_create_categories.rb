class CreateCategories < ActiveRecord::Migration[8.0]
  def change
    enable_extension "pg_trgm" unless extension_enabled?("pg_trgm")

    create_table :categories do |t|
      t.string :name, null: false
      t.string :slug, null: false
      t.text :description

      t.timestamps
    end

    add_index :categories, :slug, unique: true
    add_index :categories, :name, using: :gin, opclass: :gin_trgm_ops, name: "index_categories_on_name_trgm"
  end
end
