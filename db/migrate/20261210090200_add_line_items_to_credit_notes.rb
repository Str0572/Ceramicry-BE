class AddLineItemsToCreditNotes < ActiveRecord::Migration[8.0]
  def change
    add_column :credit_notes, :line_items, :jsonb, default: [], null: false
  end
end
