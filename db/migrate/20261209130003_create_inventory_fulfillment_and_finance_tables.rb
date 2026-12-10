class CreateInventoryFulfillmentAndFinanceTables < ActiveRecord::Migration[8.0]
  def change
    create_table :inventory_reservations do |t|
      t.references :variant, null: false, foreign_key: true
      t.references :account, null: false, foreign_key: true
      t.references :order, foreign_key: true
      t.integer :quantity, null: false
      t.string :status, default: "active", null: false
      t.datetime :expires_at, null: false
      t.datetime :released_at
      t.datetime :confirmed_at
      t.timestamps
    end
    add_index :inventory_reservations, [ :status, :expires_at ]
    add_check_constraint :inventory_reservations, "quantity > 0", name: "check_inventory_reservations_qty_positive"

    create_table :stock_movements do |t|
      t.references :variant, null: false, foreign_key: true
      t.references :product, null: false, foreign_key: true
      t.references :order, foreign_key: true
      t.string :actor_type
      t.bigint :actor_id
      t.string :movement_type, null: false
      t.integer :quantity_change, null: false
      t.integer :previous_stock, null: false
      t.integer :new_stock, null: false
      t.string :reason, null: false
      t.jsonb :metadata, default: {}, null: false
      t.timestamps
    end
    add_index :stock_movements, [ :actor_type, :actor_id ]
    add_index :stock_movements, [ :variant_id, :created_at ]
    add_index :stock_movements, :movement_type

    create_table :inventory_alerts do |t|
      t.references :variant, null: false, foreign_key: true
      t.string :alert_type, null: false
      t.string :status, default: "open", null: false
      t.string :message, null: false
      t.integer :stock_at_alert, null: false
      t.datetime :resolved_at
      t.timestamps
    end
    add_index :inventory_alerts, [ :variant_id, :alert_type, :status ], name: "idx_inventory_alerts_variant_type_status"

    create_table :shipments do |t|
      t.references :order, null: false, foreign_key: true
      t.string :shipment_number, null: false
      t.string :carrier, default: "shiprocket", null: false
      t.string :courier_name
      t.string :awb_code
      t.string :tracking_url
      t.string :status, default: "pending", null: false
      t.references :shiprocket_shipment, foreign_key: true
      t.integer :delivery_attempts, default: 0, null: false
      t.string :failed_reason
      t.text :ndr_notes
      t.datetime :shipped_at
      t.datetime :delivered_at
      t.datetime :rto_at
      t.decimal :shipping_cost, precision: 10, scale: 2
      t.timestamps
    end
    add_index :shipments, :shipment_number, unique: true
    add_index :shipments, :awb_code
    add_index :shipments, :status

    create_table :shipment_items do |t|
      t.references :shipment, null: false, foreign_key: true
      t.references :order_item, null: false, foreign_key: true
      t.integer :quantity, null: false
      t.timestamps
    end
    add_index :shipment_items, [ :shipment_id, :order_item_id ], unique: true

    create_table :shipment_tracking_events do |t|
      t.references :order, null: false, foreign_key: true
      t.references :shiprocket_shipment, null: false, foreign_key: true
      t.string :awb_code
      t.string :sr_status_code
      t.string :sr_status, null: false
      t.string :normalized_status
      t.text :description
      t.string :location
      t.datetime :event_time, null: false
      t.string :event_fingerprint, null: false
      t.string :source, default: "webhook", null: false
      t.jsonb :raw_payload, default: {}, null: false
      t.timestamps
    end
    add_index :shipment_tracking_events, [ :shiprocket_shipment_id, :event_fingerprint ],
              unique: true, name: "idx_shipment_tracking_events_dedup"
    add_index :shipment_tracking_events, [ :order_id, :event_time ], name: "idx_shipment_tracking_events_order_time"

    create_table :ndr_records do |t|
      t.references :order, null: false, foreign_key: true
      t.references :shiprocket_shipment, null: false, foreign_key: true
      t.string :awb_code
      t.string :courier_name
      t.integer :attempt_number, default: 1, null: false
      t.string :ndr_reason, null: false
      t.string :status, default: "open", null: false
      t.string :action_taken
      t.jsonb :action_payload, default: {}, null: false
      t.string :action_status
      t.jsonb :courier_response, default: {}, null: false
      t.datetime :action_submitted_at
      t.references :submitted_by, foreign_key: { to_table: :admin_users }
      t.datetime :reported_at, null: false
      t.timestamps
    end
    add_index :ndr_records, :status
    add_index :ndr_records, :awb_code
    add_index :ndr_records, [ :order_id, :reported_at ]

    create_table :rto_inspections do |t|
      t.references :order, null: false, foreign_key: true
      t.references :shiprocket_shipment, foreign_key: true
      t.references :admin_user, foreign_key: true
      t.string :status, default: "pending_verification", null: false
      t.string :rto_reason
      t.text :notes
      t.jsonb :item_results, default: [], null: false
      t.datetime :verified_at
      t.timestamps
    end
    add_index :rto_inspections, :status

    create_table :shiprocket_integration_logs do |t|
      t.references :order, foreign_key: true
      t.references :shiprocket_shipment, foreign_key: true
      t.string :operation, null: false
      t.string :endpoint, null: false
      t.string :http_method, null: false
      t.integer :http_status
      t.boolean :success, default: false, null: false
      t.integer :duration_ms
      t.text :error_message
      t.jsonb :request_summary, default: {}, null: false
      t.jsonb :response_summary, default: {}, null: false
      t.timestamps
    end
    add_index :shiprocket_integration_logs, :operation
    add_index :shiprocket_integration_logs, :success
    add_index :shiprocket_integration_logs, :created_at

    create_table :order_activities do |t|
      t.references :order, null: false, foreign_key: true
      t.string :actor_type
      t.bigint :actor_id
      t.string :activity_type, null: false
      t.text :description, null: false
      t.boolean :visible_to_customer, default: true, null: false
      t.jsonb :metadata, default: {}, null: false
      t.timestamps
    end
    add_index :order_activities, [ :order_id, :created_at ]
    add_index :order_activities, [ :actor_type, :actor_id ]

    create_table :return_requests do |t|
      t.string :return_number, null: false
      t.references :order, null: false, foreign_key: true
      t.references :account, null: false, foreign_key: true
      t.string :reason, null: false
      t.text :comments
      t.string :status, default: "requested", null: false
      t.string :inspection_status, default: "pending", null: false
      t.text :inspection_notes
      t.decimal :refund_amount, precision: 10, scale: 2, default: 0.0, null: false
      t.references :reviewed_by, foreign_key: { to_table: :admin_users }
      t.datetime :approved_at
      t.datetime :received_at
      t.datetime :inspected_at
      t.datetime :refunded_at
      t.timestamps
    end
    add_index :return_requests, :return_number, unique: true
    add_index :return_requests, :status

    create_table :return_items do |t|
      t.references :return_request, null: false, foreign_key: true
      t.references :order_item, null: false, foreign_key: true
      t.integer :quantity, null: false
      t.string :condition, default: "unopened", null: false
      t.string :disposition, default: "pending", null: false
      t.decimal :refund_amount, precision: 10, scale: 2, default: 0.0, null: false
      t.timestamps
    end

    create_table :payment_transactions do |t|
      t.string :transaction_number, null: false
      t.references :order, null: false, foreign_key: true
      t.references :account, null: false, foreign_key: true
      t.string :gateway, null: false
      t.string :gateway_order_id
      t.string :gateway_payment_id
      t.string :payment_method, null: false
      t.decimal :amount, precision: 10, scale: 2, null: false
      t.decimal :gateway_fee, precision: 10, scale: 2, default: 0.0, null: false
      t.string :currency, default: "INR", null: false
      t.string :status, default: "initiated", null: false
      t.string :idempotency_key
      t.jsonb :gateway_response, default: {}, null: false
      t.datetime :verified_at
      t.datetime :settled_at
      t.string :settlement_reference
      t.timestamps
    end
    add_index :payment_transactions, :transaction_number, unique: true
    add_index :payment_transactions, :idempotency_key, unique: true, where: "idempotency_key IS NOT NULL"
    add_index :payment_transactions, :gateway_payment_id
    add_index :payment_transactions, :status

    create_table :refunds do |t|
      t.string :refund_number, null: false
      t.references :order, null: false, foreign_key: true
      t.references :payment_transaction, foreign_key: true
      t.references :return_request, foreign_key: true
      t.decimal :amount, precision: 10, scale: 2, null: false
      t.string :reason, null: false
      t.string :status, default: "pending", null: false
      t.string :gateway_refund_id
      t.jsonb :gateway_response, default: {}, null: false
      t.references :processed_by, foreign_key: { to_table: :admin_users }
      t.datetime :processed_at
      t.timestamps
    end
    add_index :refunds, :refund_number, unique: true
    add_index :refunds, :status
    add_check_constraint :refunds, "amount > 0", name: "check_refunds_amount_positive"

    create_table :cod_collections do |t|
      t.references :order, null: false, foreign_key: true, index: { unique: true }
      t.string :awb_code
      t.string :courier_name
      t.decimal :expected_amount, precision: 10, scale: 2, null: false
      t.decimal :collected_amount, precision: 10, scale: 2, default: 0.0, null: false
      t.decimal :remitted_amount, precision: 10, scale: 2, default: 0.0, null: false
      t.string :status, default: "pending", null: false
      t.datetime :collected_at
      t.datetime :remitted_at
      t.string :remittance_reference
      t.string :utr_number
      t.jsonb :remittance_payload, default: {}, null: false
      t.datetime :last_synced_at
      t.text :notes
      t.timestamps
    end
    add_index :cod_collections, :status
    add_index :cod_collections, :awb_code

    create_table :payment_reconciliations do |t|
      t.references :order, null: false, foreign_key: true
      t.references :payment_transaction, foreign_key: true
      t.date :reconciliation_date, null: false
      t.decimal :expected_amount, precision: 10, scale: 2, null: false
      t.decimal :gateway_amount, precision: 10, scale: 2, default: 0.0, null: false
      t.decimal :gateway_fee, precision: 10, scale: 2, default: 0.0, null: false
      t.decimal :settlement_amount, precision: 10, scale: 2, default: 0.0, null: false
      t.string :status, default: "matched", null: false
      t.string :discrepancy_reason
      t.text :notes
      t.timestamps
    end
    add_index :payment_reconciliations, :status
    add_index :payment_reconciliations, :reconciliation_date

    create_table :credit_notes do |t|
      t.string :credit_note_number, null: false
      t.references :order, null: false, foreign_key: true
      t.references :return_request, foreign_key: true
      t.references :refund, foreign_key: true
      t.string :original_invoice_number
      t.decimal :subtotal_adjustment, precision: 10, scale: 2, default: 0.0, null: false
      t.decimal :cgst_adjustment, precision: 10, scale: 2, default: 0.0, null: false
      t.decimal :sgst_adjustment, precision: 10, scale: 2, default: 0.0, null: false
      t.decimal :igst_adjustment, precision: 10, scale: 2, default: 0.0, null: false
      t.decimal :total_amount, precision: 10, scale: 2, default: 0.0, null: false
      t.string :reason, null: false
      t.datetime :issued_at, null: false
      t.timestamps
    end
    add_index :credit_notes, :credit_note_number, unique: true

    create_table :webhook_events do |t|
      t.string :provider, null: false
      t.string :event_key, null: false
      t.string :event_type
      t.string :status, default: "received", null: false
      t.jsonb :payload, default: {}, null: false
      t.text :error_message
      t.datetime :processed_at
      t.timestamps
    end
    add_index :webhook_events, [ :provider, :event_key ], unique: true
    add_index :webhook_events, :status
  end
end
