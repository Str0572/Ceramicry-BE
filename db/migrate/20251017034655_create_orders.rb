class CreateOrders < ActiveRecord::Migration[8.0]
  def change
    create_table :orders do |t|
      t.references :account, null: false, foreign_key: true
      t.references :shipping_address, null: false, foreign_key: { to_table: :addresses }
      t.references :billing_address, null: false, foreign_key: { to_table: :addresses }
      t.references :offer, foreign_key: true
      t.bigint :marketing_campaign_id
      t.string :order_number, null: false
      t.string :invoice_number
      t.datetime :invoice_issued_at
      t.string :status, default: "pending", null: false
      t.string :shipment_status, default: "not_shipped", null: false
      t.string :return_status, default: "none", null: false
      t.string :refund_status, default: "none", null: false
      t.decimal :subtotal, precision: 10, scale: 2, default: 0.0, null: false
      t.decimal :tax_amount, precision: 10, scale: 2, default: 0.0, null: false
      t.decimal :cgst_amount, precision: 10, scale: 2, default: 0.0, null: false
      t.decimal :sgst_amount, precision: 10, scale: 2, default: 0.0, null: false
      t.decimal :igst_amount, precision: 10, scale: 2, default: 0.0, null: false
      t.string :gst_type
      t.string :place_of_supply
      t.string :seller_state
      t.decimal :shipping_amount, precision: 10, scale: 2, default: 0.0, null: false
      t.decimal :shipping_cost_estimated, precision: 10, scale: 2
      t.decimal :shipping_cost_actual, precision: 10, scale: 2
      t.decimal :discount_amount, precision: 10, scale: 2, default: 0.0, null: false
      t.decimal :automatic_discount_amount, precision: 10, scale: 2, default: 0.0, null: false
      t.decimal :total_amount, precision: 10, scale: 2, default: 0.0, null: false
      t.string :payment_method
      t.string :payment_status, default: "pending", null: false
      t.text :notes
      t.string :ndr_status
      t.string :ndr_reason
      t.integer :ndr_attempts, default: 0, null: false
      t.string :rto_status
      t.datetime :rto_initiated_at
      t.datetime :rto_delivered_at
      t.datetime :packed_at
      t.datetime :ready_to_ship_at
      t.datetime :shipped_at
      t.datetime :delivered_at
      t.datetime :cancelled_at
      t.datetime :estimated_delivery

      t.timestamps
    end

    add_index :orders, :order_number, unique: true
    add_index :orders, :invoice_number, unique: true, where: "invoice_number IS NOT NULL"
    add_index :orders, :status
    add_index :orders, :shipment_status
    add_index :orders, :return_status
    add_index :orders, :refund_status
    add_index :orders, :payment_status
    add_index :orders, :created_at
  end
end
