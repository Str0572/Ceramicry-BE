class CreateBusinessSettingsAndLegalPages < ActiveRecord::Migration[8.0]
  def change
    create_table :business_settings do |t|
      t.string :business_name, default: "Ceramicry", null: false
      t.string :legal_name, default: "Ceramicry Studio Private Limited", null: false
      t.text :address
      t.string :state, default: "Delhi", null: false
      t.string :pincode, default: "110053"
      t.string :gstin
      t.string :pan
      t.string :cin
      t.string :support_email, default: "support@ceramicry.in", null: false
      t.string :support_phone, default: "+91 99900-21009"
      t.string :grievance_officer_name
      t.string :grievance_officer_email
      t.string :grievance_officer_phone
      t.string :invoice_prefix, default: "CRM", null: false
      t.integer :next_invoice_sequence, default: 1, null: false
      t.string :credit_note_prefix, default: "CN", null: false
      t.integer :next_credit_note_sequence, default: 1, null: false
      t.decimal :free_shipping_threshold, precision: 10, scale: 2, default: 10_000.0, null: false
      t.decimal :default_shipping_fee, precision: 10, scale: 2, default: 199.0, null: false
      t.integer :default_processing_days, default: 1, null: false
      t.integer :dispatch_cutoff_hour, default: 14, null: false
      t.jsonb :holidays, default: [], null: false
      t.integer :abandoned_cart_hours, default: 2, null: false
      t.string :ga4_measurement_id
      t.string :meta_pixel_id
      t.string :google_ads_id
      t.boolean :email_enabled, default: true, null: false
      t.boolean :push_enabled, default: true, null: false
      t.jsonb :recommendation_config, default: {}, null: false
      t.boolean :shiprocket_enabled, default: true, null: false
      t.string :shiprocket_pickup_location
      t.decimal :shiprocket_default_weight, precision: 8, scale: 3, default: 0.5, null: false
      t.decimal :shiprocket_default_length, precision: 8, scale: 2, default: 10.0, null: false
      t.decimal :shiprocket_default_breadth, precision: 8, scale: 2, default: 10.0, null: false
      t.decimal :shiprocket_default_height, precision: 8, scale: 2, default: 10.0, null: false
      t.datetime :shiprocket_last_synced_at
      t.text :shiprocket_last_error

      t.timestamps
    end

    create_table :legal_pages do |t|
      t.string :slug, null: false
      t.string :title, null: false
      t.text :content, null: false
      t.boolean :active, default: true, null: false
      t.string :version, default: "1.0", null: false
      t.datetime :published_at

      t.timestamps
    end
    add_index :legal_pages, :slug, unique: true
  end
end
