# frozen_string_literal: true

class DeviseCreateAdminUsers < ActiveRecord::Migration[8.0]
  def change
    create_table :admin_users do |t|
      t.string :email, null: false, default: ""
      t.string :encrypted_password, null: false, default: ""
      t.string :reset_password_token
      t.datetime :reset_password_sent_at
      t.datetime :remember_created_at

      t.string :last_login_ip
      t.datetime :last_login_at
      t.integer :failed_attempts, default: 0, null: false
      t.datetime :locked_until
      t.integer :session_token_version, default: 0, null: false

      t.timestamps null: false
    end

    add_index :admin_users, :email, unique: true
    add_index :admin_users, :reset_password_token, unique: true
  end
end
