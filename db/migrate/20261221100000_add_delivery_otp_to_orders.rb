class AddDeliveryOtpToOrders < ActiveRecord::Migration[8.1]
  def change
    add_column :orders, :delivery_otp, :string
    add_column :orders, :delivery_otp_verified_at, :datetime
    add_column :orders, :delivery_otp_attempts, :integer, default: 0, null: false
  end
end
