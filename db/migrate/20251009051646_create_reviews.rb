class CreateReviews < ActiveRecord::Migration[8.0]
  def change
    create_table :reviews do |t|
      t.references :account, null: false, foreign_key: true
      t.references :product, null: false, foreign_key: true
      t.string :title
      t.text :comment
      t.integer :rating
      t.boolean :verified, default: false
      t.boolean :hidden, default: false, null: false

      t.timestamps
    end

    add_index :reviews, [ :account_id, :product_id ], unique: true
  end
end
