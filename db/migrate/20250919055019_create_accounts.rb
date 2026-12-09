class CreateAccounts < ActiveRecord::Migration[8.0]
  def change
    create_table :accounts do |t|
      t.string :full_name, null: false
      t.string :email, null: false
      t.string :mobile
      t.boolean :status, default: true
      t.string :password_digest
      t.string :otp_pin
      t.datetime :otp_sent_at
      t.integer :otp_attempts, default: 0, null: false
      t.datetime :otp_locked_until
      t.string :reset_password_token
      t.datetime :reset_password_sent_at
      t.integer :token_version, default: 0, null: false
      t.datetime :deleted_at
      t.datetime :anonymized_at
      t.datetime :deletion_requested_at
      t.datetime :last_order_at

      t.timestamps
    end

    add_index :accounts, :email, unique: true, where: "deleted_at IS NULL", name: "index_accounts_on_email"
    add_index :accounts, :reset_password_token, unique: true
    add_index :accounts, :deleted_at
  end
end
