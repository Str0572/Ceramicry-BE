class AddArchivedAtToAddresses < ActiveRecord::Migration[8.0]
  def change
    add_column :addresses, :archived_at, :datetime
    add_index :addresses, [ :account_id, :archived_at ]
  end
end
