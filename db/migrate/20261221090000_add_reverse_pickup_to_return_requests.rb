class AddReversePickupToReturnRequests < ActiveRecord::Migration[8.1]
  def change
    add_column :return_requests, :sr_return_order_id, :string
    add_column :return_requests, :sr_return_shipment_id, :string
    add_column :return_requests, :return_awb_code, :string
    add_column :return_requests, :return_courier_name, :string
    add_column :return_requests, :return_pickup_booked_at, :datetime
    add_column :return_requests, :return_pickup_error, :text
    add_index :return_requests, :return_awb_code
    add_index :return_requests, :sr_return_shipment_id
  end
end
