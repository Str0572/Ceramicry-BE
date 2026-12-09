class CreateShiprocketShipments < ActiveRecord::Migration[8.0]
  def change
    create_table :shiprocket_shipments do |t|
      t.references :order, null: false, foreign_key: true
      t.bigint :sr_order_id
      t.bigint :sr_shipment_id
      t.string :awb_code
      t.integer :courier_company_id
      t.string :courier_name
      t.string :status
      t.string :last_shiprocket_status
      t.string :tracking_url
      t.datetime :awb_assigned_at
      t.string :pickup_status
      t.datetime :pickup_scheduled_date
      t.datetime :pickup_confirmed_at
      t.string :pickup_token_number
      t.text :pickup_error
      t.datetime :picked_up_at
      t.datetime :delivered_at
      t.datetime :cancelled_at
      t.datetime :rto_initiated_at
      t.datetime :rto_delivered_at
      t.string :rto_reason
      t.datetime :rto_verified_at
      t.text :rto_verification_notes
      t.string :label_url
      t.string :manifest_url
      t.string :invoice_url
      t.datetime :estimated_delivery_date
      t.decimal :estimated_shipping_cost, precision: 10, scale: 2
      t.decimal :actual_shipping_cost, precision: 10, scale: 2
      t.text :last_error
      t.datetime :last_event_at
      t.datetime :last_synced_at
      t.jsonb :raw_order_response
      t.jsonb :raw_courier_response
      t.jsonb :raw_tracking_response, default: {}, null: false
      t.jsonb :raw_pickup_response, default: {}, null: false

      t.timestamps
    end

    add_index :shiprocket_shipments, :sr_order_id
    add_index :shiprocket_shipments, :sr_shipment_id
    add_index :shiprocket_shipments, :awb_code
    add_index :shiprocket_shipments, :status
    add_index :shiprocket_shipments, :pickup_status
  end
end
