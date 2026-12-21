# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_21_110000) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"
  enable_extension "pg_trgm"

  create_table "abandoned_cart_events", force: :cascade do |t|
    t.bigint "cart_id", null: false
    t.bigint "account_id", null: false
    t.string "recovery_token", null: false
    t.decimal "cart_total", precision: 10, scale: 2, default: "0.0", null: false
    t.integer "items_count", default: 0, null: false
    t.string "status", default: "detected", null: false
    t.datetime "reminded_at"
    t.string "reminder_channel"
    t.datetime "recovered_at"
    t.bigint "recovered_order_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "status"], name: "index_abandoned_cart_events_on_account_id_and_status"
    t.index ["account_id"], name: "index_abandoned_cart_events_on_account_id"
    t.index ["cart_id"], name: "index_abandoned_cart_events_on_cart_id"
    t.index ["recovered_order_id"], name: "index_abandoned_cart_events_on_recovered_order_id"
    t.index ["recovery_token"], name: "index_abandoned_cart_events_on_recovery_token", unique: true
  end

  create_table "accounts", force: :cascade do |t|
    t.string "full_name", null: false
    t.string "email", null: false
    t.string "mobile"
    t.boolean "status", default: true
    t.string "password_digest"
    t.string "otp_pin"
    t.datetime "otp_sent_at"
    t.integer "otp_attempts", default: 0, null: false
    t.datetime "otp_locked_until"
    t.string "reset_password_token"
    t.datetime "reset_password_sent_at"
    t.integer "token_version", default: 0, null: false
    t.datetime "deleted_at"
    t.datetime "anonymized_at"
    t.datetime "deletion_requested_at"
    t.datetime "last_order_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "email_verified_at"
    t.string "email_verification_otp"
    t.datetime "email_verification_sent_at"
    t.integer "email_verification_attempts", default: 0, null: false
    t.integer "failed_login_attempts", default: 0, null: false
    t.datetime "login_locked_until"
    t.index ["deleted_at"], name: "index_accounts_on_deleted_at"
    t.index ["email"], name: "index_accounts_on_email", unique: true, where: "(deleted_at IS NULL)"
    t.index ["reset_password_token"], name: "index_accounts_on_reset_password_token", unique: true
  end

  create_table "active_storage_attachments", force: :cascade do |t|
    t.string "name", null: false
    t.string "record_type", null: false
    t.bigint "record_id", null: false
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.string "key", null: false
    t.string "filename", null: false
    t.string "content_type"
    t.text "metadata"
    t.string "service_name", null: false
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.datetime "created_at", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "addresses", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "name", null: false
    t.string "phone", null: false
    t.string "address_line1", null: false
    t.string "address_line2"
    t.string "city", null: false
    t.string "state", null: false
    t.string "pincode", null: false
    t.string "country", default: "India", null: false
    t.integer "address_type", default: 0
    t.boolean "is_default", default: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "gstin"
    t.string "company_name"
    t.string "state_code", limit: 2
    t.datetime "archived_at"
    t.index ["account_id", "archived_at"], name: "index_addresses_on_account_id_and_archived_at"
    t.index ["account_id", "is_default"], name: "index_addresses_on_account_id_and_is_default"
    t.index ["account_id"], name: "index_addresses_on_account_id"
  end

  create_table "admin_login_histories", force: :cascade do |t|
    t.bigint "admin_user_id"
    t.string "email", null: false
    t.string "ip_address"
    t.string "user_agent"
    t.string "status", null: false
    t.boolean "suspicious", default: false, null: false
    t.string "failure_reason"
    t.datetime "logged_in_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["admin_user_id", "logged_in_at"], name: "index_admin_login_histories_on_admin_user_id_and_logged_in_at"
    t.index ["admin_user_id"], name: "index_admin_login_histories_on_admin_user_id"
    t.index ["suspicious"], name: "index_admin_login_histories_on_suspicious"
  end

  create_table "admin_users", force: :cascade do |t|
    t.string "email", default: "", null: false
    t.string "encrypted_password", default: "", null: false
    t.string "reset_password_token"
    t.datetime "reset_password_sent_at"
    t.datetime "remember_created_at"
    t.string "last_login_ip"
    t.datetime "last_login_at"
    t.integer "failed_attempts", default: 0, null: false
    t.datetime "locked_until"
    t.integer "session_token_version", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["email"], name: "index_admin_users_on_email", unique: true
    t.index ["reset_password_token"], name: "index_admin_users_on_reset_password_token", unique: true
  end

  create_table "audit_logs", force: :cascade do |t|
    t.string "actor_type"
    t.bigint "actor_id"
    t.string "actor_label"
    t.string "action", null: false
    t.string "resource_type", null: false
    t.string "resource_id"
    t.jsonb "before_data", default: {}, null: false
    t.jsonb "after_data", default: {}, null: false
    t.string "ip_address"
    t.string "request_id"
    t.datetime "created_at", null: false
    t.index ["actor_type", "actor_id"], name: "index_audit_logs_on_actor_type_and_actor_id"
    t.index ["created_at"], name: "index_audit_logs_on_created_at"
    t.index ["resource_type", "resource_id"], name: "index_audit_logs_on_resource_type_and_resource_id"
  end

  create_table "automatic_discounts", force: :cascade do |t|
    t.string "name", null: false
    t.string "discount_type", default: "percentage", null: false
    t.string "scope_type", default: "all", null: false
    t.decimal "discount_value", precision: 10, scale: 2, default: "0.0", null: false
    t.decimal "max_discount_amount", precision: 10, scale: 2
    t.decimal "min_order_amount", precision: 10, scale: 2, default: "0.0", null: false
    t.integer "buy_quantity"
    t.integer "get_quantity"
    t.jsonb "target_ids", default: [], null: false
    t.datetime "starts_at"
    t.datetime "ends_at"
    t.boolean "active", default: true, null: false
    t.integer "priority", default: 1, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["active", "starts_at", "ends_at"], name: "index_automatic_discounts_on_active_and_starts_at_and_ends_at"
  end

  create_table "business_settings", force: :cascade do |t|
    t.string "business_name", default: "Ceramicry", null: false
    t.string "legal_name", default: "Ceramicry Studio Private Limited", null: false
    t.text "address"
    t.string "state", default: "Delhi", null: false
    t.string "pincode", default: "110053"
    t.string "gstin"
    t.string "pan"
    t.string "cin"
    t.string "support_email", default: "support@ceramicry.in", null: false
    t.string "support_phone", default: "+91 99900-21009"
    t.string "grievance_officer_name"
    t.string "grievance_officer_email"
    t.string "grievance_officer_phone"
    t.string "invoice_prefix", default: "CRM", null: false
    t.integer "next_invoice_sequence", default: 1, null: false
    t.string "credit_note_prefix", default: "CN", null: false
    t.integer "next_credit_note_sequence", default: 1, null: false
    t.decimal "free_shipping_threshold", precision: 10, scale: 2, default: "10000.0", null: false
    t.decimal "default_shipping_fee", precision: 10, scale: 2, default: "199.0", null: false
    t.integer "default_processing_days", default: 1, null: false
    t.integer "dispatch_cutoff_hour", default: 14, null: false
    t.jsonb "holidays", default: [], null: false
    t.integer "abandoned_cart_hours", default: 2, null: false
    t.string "ga4_measurement_id"
    t.string "meta_pixel_id"
    t.string "google_ads_id"
    t.boolean "email_enabled", default: true, null: false
    t.boolean "push_enabled", default: true, null: false
    t.jsonb "recommendation_config", default: {}, null: false
    t.boolean "shiprocket_enabled", default: true, null: false
    t.string "shiprocket_pickup_location"
    t.decimal "shiprocket_default_weight", precision: 8, scale: 3, default: "0.5", null: false
    t.decimal "shiprocket_default_length", precision: 8, scale: 2, default: "10.0", null: false
    t.decimal "shiprocket_default_breadth", precision: 8, scale: 2, default: "10.0", null: false
    t.decimal "shiprocket_default_height", precision: 8, scale: 2, default: "10.0", null: false
    t.datetime "shiprocket_last_synced_at"
    t.text "shiprocket_last_error"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "gtm_container_id"
  end

  create_table "cart_items", force: :cascade do |t|
    t.bigint "cart_id", null: false
    t.bigint "product_id", null: false
    t.bigint "variant_id"
    t.integer "qty"
    t.decimal "total_price", precision: 10, scale: 2, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["cart_id", "product_id", "variant_id"], name: "index_cart_items_uniqueness", unique: true
    t.index ["cart_id"], name: "index_cart_items_on_cart_id"
    t.index ["product_id"], name: "index_cart_items_on_product_id"
    t.index ["variant_id"], name: "index_cart_items_on_variant_id"
    t.check_constraint "qty > 0", name: "check_cart_items_qty_positive"
  end

  create_table "carts", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "offer_code"
    t.index ["account_id"], name: "index_carts_on_account_id"
  end

  create_table "categories", force: :cascade do |t|
    t.string "name", null: false
    t.string "slug", null: false
    t.text "description"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["name"], name: "index_categories_on_name_trgm", opclass: :gin_trgm_ops, using: :gin
    t.index ["slug"], name: "index_categories_on_slug", unique: true
  end

  create_table "cod_collections", force: :cascade do |t|
    t.bigint "order_id", null: false
    t.string "awb_code"
    t.string "courier_name"
    t.decimal "expected_amount", precision: 10, scale: 2, null: false
    t.decimal "collected_amount", precision: 10, scale: 2, default: "0.0", null: false
    t.decimal "remitted_amount", precision: 10, scale: 2, default: "0.0", null: false
    t.string "status", default: "pending", null: false
    t.datetime "collected_at"
    t.datetime "remitted_at"
    t.string "remittance_reference"
    t.string "utr_number"
    t.jsonb "remittance_payload", default: {}, null: false
    t.datetime "last_synced_at"
    t.text "notes"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["awb_code"], name: "index_cod_collections_on_awb_code"
    t.index ["order_id"], name: "index_cod_collections_on_order_id", unique: true
    t.index ["status"], name: "index_cod_collections_on_status"
  end

  create_table "contact_messages", force: :cascade do |t|
    t.string "name", null: false
    t.string "email", null: false
    t.string "phone"
    t.string "inquiry_type", default: "general", null: false
    t.string "subject", null: false
    t.text "message", null: false
    t.string "status", default: "new", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_at"], name: "index_contact_messages_on_created_at"
    t.index ["status"], name: "index_contact_messages_on_status"
  end

  create_table "credit_notes", force: :cascade do |t|
    t.string "credit_note_number", null: false
    t.bigint "order_id", null: false
    t.bigint "return_request_id"
    t.bigint "refund_id"
    t.string "original_invoice_number"
    t.decimal "subtotal_adjustment", precision: 10, scale: 2, default: "0.0", null: false
    t.decimal "cgst_adjustment", precision: 10, scale: 2, default: "0.0", null: false
    t.decimal "sgst_adjustment", precision: 10, scale: 2, default: "0.0", null: false
    t.decimal "igst_adjustment", precision: 10, scale: 2, default: "0.0", null: false
    t.decimal "total_amount", precision: 10, scale: 2, default: "0.0", null: false
    t.string "reason", null: false
    t.datetime "issued_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.jsonb "line_items", default: [], null: false
    t.index ["credit_note_number"], name: "index_credit_notes_on_credit_note_number", unique: true
    t.index ["order_id"], name: "index_credit_notes_on_order_id"
    t.index ["refund_id"], name: "index_credit_notes_on_refund_id"
    t.index ["return_request_id"], name: "index_credit_notes_on_return_request_id"
  end

  create_table "inventory_alerts", force: :cascade do |t|
    t.bigint "variant_id", null: false
    t.string "alert_type", null: false
    t.string "status", default: "open", null: false
    t.string "message", null: false
    t.integer "stock_at_alert", null: false
    t.datetime "resolved_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["variant_id", "alert_type", "status"], name: "idx_inventory_alerts_variant_type_status"
    t.index ["variant_id"], name: "index_inventory_alerts_on_variant_id"
  end

  create_table "inventory_reservations", force: :cascade do |t|
    t.bigint "variant_id", null: false
    t.bigint "account_id", null: false
    t.bigint "order_id"
    t.integer "quantity", null: false
    t.string "status", default: "active", null: false
    t.datetime "expires_at", null: false
    t.datetime "released_at"
    t.datetime "confirmed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_inventory_reservations_on_account_id"
    t.index ["order_id"], name: "index_inventory_reservations_on_order_id"
    t.index ["status", "expires_at"], name: "index_inventory_reservations_on_status_and_expires_at"
    t.index ["variant_id"], name: "index_inventory_reservations_on_variant_id"
    t.check_constraint "quantity > 0", name: "check_inventory_reservations_qty_positive"
  end

  create_table "legal_pages", force: :cascade do |t|
    t.string "slug", null: false
    t.string "title", null: false
    t.text "content", null: false
    t.boolean "active", default: true, null: false
    t.string "version", default: "1.0", null: false
    t.datetime "published_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["slug"], name: "index_legal_pages_on_slug", unique: true
  end

  create_table "marketing_campaigns", force: :cascade do |t|
    t.string "title", null: false
    t.string "slug", null: false
    t.string "campaign_type", default: "banner", null: false
    t.string "banner_title"
    t.text "banner_subtitle"
    t.string "cta_text"
    t.string "cta_url"
    t.datetime "starts_at"
    t.datetime "ends_at"
    t.boolean "active", default: true, null: false
    t.jsonb "target_product_ids", default: [], null: false
    t.jsonb "target_category_ids", default: [], null: false
    t.bigint "offer_id"
    t.integer "impressions_count", default: 0, null: false
    t.integer "clicks_count", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["active", "starts_at", "ends_at"], name: "index_marketing_campaigns_on_active_and_starts_at_and_ends_at"
    t.index ["offer_id"], name: "index_marketing_campaigns_on_offer_id"
    t.index ["slug"], name: "index_marketing_campaigns_on_slug", unique: true
  end

  create_table "ndr_records", force: :cascade do |t|
    t.bigint "order_id", null: false
    t.bigint "shiprocket_shipment_id", null: false
    t.string "awb_code"
    t.string "courier_name"
    t.integer "attempt_number", default: 1, null: false
    t.string "ndr_reason", null: false
    t.string "status", default: "open", null: false
    t.string "action_taken"
    t.jsonb "action_payload", default: {}, null: false
    t.string "action_status"
    t.jsonb "courier_response", default: {}, null: false
    t.datetime "action_submitted_at"
    t.bigint "submitted_by_id"
    t.datetime "reported_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["awb_code"], name: "index_ndr_records_on_awb_code"
    t.index ["order_id", "reported_at"], name: "index_ndr_records_on_order_id_and_reported_at"
    t.index ["order_id"], name: "index_ndr_records_on_order_id"
    t.index ["shiprocket_shipment_id"], name: "index_ndr_records_on_shiprocket_shipment_id"
    t.index ["status"], name: "index_ndr_records_on_status"
    t.index ["submitted_by_id"], name: "index_ndr_records_on_submitted_by_id"
  end

  create_table "notification_delivery_logs", force: :cascade do |t|
    t.bigint "notification_id"
    t.bigint "account_id"
    t.string "channel", null: false
    t.string "event_type", null: false
    t.string "recipient"
    t.string "status", default: "queued", null: false
    t.integer "attempts", default: 0, null: false
    t.text "error_message"
    t.string "idempotency_key"
    t.datetime "sent_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_notification_delivery_logs_on_account_id"
    t.index ["channel"], name: "index_notification_delivery_logs_on_channel"
    t.index ["idempotency_key"], name: "index_notification_delivery_logs_on_idempotency_key", unique: true, where: "(idempotency_key IS NOT NULL)"
    t.index ["notification_id"], name: "index_notification_delivery_logs_on_notification_id"
    t.index ["status"], name: "index_notification_delivery_logs_on_status"
  end

  create_table "notification_preferences", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.boolean "in_app_enabled", default: true, null: false
    t.boolean "email_enabled", default: true, null: false
    t.boolean "push_enabled", default: true, null: false
    t.boolean "order_updates", default: true, null: false
    t.boolean "payment_updates", default: true, null: false
    t.boolean "delivery_updates", default: true, null: false
    t.boolean "support_updates", default: true, null: false
    t.boolean "promotional_opt_in", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_notification_preferences_on_account_id", unique: true
  end

  create_table "notification_templates", force: :cascade do |t|
    t.string "event_type", null: false
    t.string "title_template", null: false
    t.text "body_template", null: false
    t.boolean "in_app_enabled", default: true, null: false
    t.boolean "email_enabled", default: true, null: false
    t.boolean "push_enabled", default: false, null: false
    t.boolean "is_promotional", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["event_type"], name: "index_notification_templates_on_event_type", unique: true
  end

  create_table "notifications", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "event_type", null: false
    t.string "title", null: false
    t.text "message", null: false
    t.string "action_url"
    t.string "notifiable_type"
    t.bigint "notifiable_id"
    t.jsonb "metadata", default: {}, null: false
    t.datetime "read_at"
    t.string "idempotency_key"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "read_at", "created_at"], name: "idx_notifications_account_read_created"
    t.index ["account_id"], name: "index_notifications_on_account_id"
    t.index ["idempotency_key"], name: "index_notifications_on_idempotency_key", unique: true, where: "(idempotency_key IS NOT NULL)"
    t.index ["notifiable_type", "notifiable_id"], name: "index_notifications_on_notifiable_type_and_notifiable_id"
  end

  create_table "offer_usages", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "offer_id", null: false
    t.bigint "order_id"
    t.datetime "used_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "offer_id"], name: "index_offer_usages_on_account_id_and_offer_id"
    t.index ["account_id"], name: "index_offer_usages_on_account_id"
    t.index ["offer_id"], name: "index_offer_usages_on_offer_id"
    t.index ["order_id"], name: "index_offer_usages_on_order_id"
  end

  create_table "offers", force: :cascade do |t|
    t.string "code", null: false
    t.decimal "discount", precision: 10, scale: 2, null: false
    t.decimal "min_order", precision: 10, scale: 2, default: "0.0"
    t.decimal "max_discount_amount", precision: 10, scale: 2
    t.text "description"
    t.boolean "active", default: true
    t.datetime "starts_at"
    t.datetime "expires_at"
    t.integer "usage_limit", default: 0
    t.integer "per_customer_limit", default: 1, null: false
    t.boolean "first_order_only", default: false, null: false
    t.boolean "stackable", default: false, null: false
    t.string "discount_type", default: "percentage", null: false
    t.jsonb "applicable_product_ids", default: [], null: false
    t.jsonb "applicable_category_ids", default: [], null: false
    t.jsonb "eligible_account_ids", default: [], null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "is_public", default: true, null: false
    t.integer "offer_usages_count", default: 0, null: false
    t.index ["code"], name: "index_offers_on_code", unique: true
  end

  create_table "order_activities", force: :cascade do |t|
    t.bigint "order_id", null: false
    t.string "actor_type"
    t.bigint "actor_id"
    t.string "activity_type", null: false
    t.text "description", null: false
    t.boolean "visible_to_customer", default: true, null: false
    t.jsonb "metadata", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["actor_type", "actor_id"], name: "index_order_activities_on_actor_type_and_actor_id"
    t.index ["order_id", "created_at"], name: "index_order_activities_on_order_id_and_created_at"
    t.index ["order_id"], name: "index_order_activities_on_order_id"
  end

  create_table "order_items", force: :cascade do |t|
    t.bigint "order_id", null: false
    t.bigint "product_id", null: false
    t.bigint "variant_id"
    t.integer "quantity", default: 1, null: false
    t.integer "cancelled_quantity", default: 0, null: false
    t.integer "returned_quantity", default: 0, null: false
    t.string "status", default: "active", null: false
    t.decimal "unit_price", precision: 10, scale: 2, null: false
    t.decimal "unit_cost", precision: 10, scale: 2
    t.decimal "total_price", precision: 10, scale: 2, null: false
    t.string "product_name"
    t.string "variant_details"
    t.string "hsn_code"
    t.boolean "tax_inclusive", default: false, null: false
    t.decimal "tax_amount", precision: 10, scale: 2, default: "0.0", null: false
    t.decimal "cgst_amount", precision: 10, scale: 2, default: "0.0", null: false
    t.decimal "sgst_amount", precision: 10, scale: 2, default: "0.0", null: false
    t.decimal "igst_amount", precision: 10, scale: 2, default: "0.0", null: false
    t.decimal "tax_rate", precision: 5, scale: 2, default: "0.0", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.decimal "discount_amount", precision: 10, scale: 2, default: "0.0", null: false
    t.decimal "taxable_value", precision: 10, scale: 2, default: "0.0", null: false
    t.decimal "paid_amount", precision: 10, scale: 2, default: "0.0", null: false
    t.index ["order_id", "product_id", "variant_id"], name: "index_order_items_on_order_product_variant", unique: true
    t.index ["order_id"], name: "index_order_items_on_order_id"
    t.index ["product_id"], name: "index_order_items_on_product_id"
    t.index ["variant_id"], name: "index_order_items_on_variant_id"
    t.check_constraint "quantity > 0", name: "check_order_items_quantity_positive"
  end

  create_table "order_statuses", force: :cascade do |t|
    t.bigint "order_id", null: false
    t.string "status", null: false
    t.text "notes"
    t.integer "step_index"
    t.string "user_message"
    t.datetime "estimated_delivery"
    t.string "created_by_type", default: "Account"
    t.bigint "created_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_by_type", "created_by_id"], name: "index_order_statuses_on_created_by"
    t.index ["order_id", "created_at"], name: "index_order_statuses_on_order_id_and_created_at"
    t.index ["order_id"], name: "index_order_statuses_on_order_id"
    t.index ["status"], name: "index_order_statuses_on_status"
  end

  create_table "orders", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "shipping_address_id", null: false
    t.bigint "billing_address_id", null: false
    t.bigint "offer_id"
    t.bigint "marketing_campaign_id"
    t.string "order_number", null: false
    t.string "invoice_number"
    t.datetime "invoice_issued_at"
    t.string "status", default: "pending", null: false
    t.string "shipment_status", default: "not_shipped", null: false
    t.string "return_status", default: "none", null: false
    t.string "refund_status", default: "none", null: false
    t.decimal "subtotal", precision: 10, scale: 2, default: "0.0", null: false
    t.decimal "tax_amount", precision: 10, scale: 2, default: "0.0", null: false
    t.decimal "cgst_amount", precision: 10, scale: 2, default: "0.0", null: false
    t.decimal "sgst_amount", precision: 10, scale: 2, default: "0.0", null: false
    t.decimal "igst_amount", precision: 10, scale: 2, default: "0.0", null: false
    t.string "gst_type"
    t.string "place_of_supply"
    t.string "seller_state"
    t.decimal "shipping_amount", precision: 10, scale: 2, default: "0.0", null: false
    t.decimal "shipping_cost_estimated", precision: 10, scale: 2
    t.decimal "shipping_cost_actual", precision: 10, scale: 2
    t.decimal "discount_amount", precision: 10, scale: 2, default: "0.0", null: false
    t.decimal "automatic_discount_amount", precision: 10, scale: 2, default: "0.0", null: false
    t.decimal "total_amount", precision: 10, scale: 2, default: "0.0", null: false
    t.string "payment_method"
    t.string "payment_status", default: "pending", null: false
    t.text "notes"
    t.string "ndr_status"
    t.string "ndr_reason"
    t.integer "ndr_attempts", default: 0, null: false
    t.string "rto_status"
    t.datetime "rto_initiated_at"
    t.datetime "rto_delivered_at"
    t.datetime "packed_at"
    t.datetime "ready_to_ship_at"
    t.datetime "shipped_at"
    t.datetime "delivered_at"
    t.datetime "cancelled_at"
    t.datetime "estimated_delivery"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.decimal "taxable_amount", precision: 10, scale: 2, default: "0.0", null: false
    t.decimal "shipping_taxable_value", precision: 10, scale: 2, default: "0.0", null: false
    t.decimal "shipping_tax_amount", precision: 10, scale: 2, default: "0.0", null: false
    t.decimal "shipping_tax_rate", precision: 5, scale: 2, default: "0.0", null: false
    t.string "place_of_supply_code", limit: 2
    t.string "buyer_gstin"
    t.string "buyer_legal_name"
    t.string "checkout_idempotency_key"
    t.string "cart_signature"
    t.string "delivery_otp"
    t.datetime "delivery_otp_verified_at"
    t.integer "delivery_otp_attempts", default: 0, null: false
    t.index ["account_id", "checkout_idempotency_key"], name: "index_orders_on_account_and_idempotency_key", unique: true, where: "(checkout_idempotency_key IS NOT NULL)"
    t.index ["account_id"], name: "index_orders_on_account_id"
    t.index ["billing_address_id"], name: "index_orders_on_billing_address_id"
    t.index ["created_at"], name: "index_orders_on_created_at"
    t.index ["invoice_number"], name: "index_orders_on_invoice_number", unique: true, where: "(invoice_number IS NOT NULL)"
    t.index ["offer_id"], name: "index_orders_on_offer_id"
    t.index ["order_number"], name: "index_orders_on_order_number", unique: true
    t.index ["payment_status"], name: "index_orders_on_payment_status"
    t.index ["refund_status"], name: "index_orders_on_refund_status"
    t.index ["return_status"], name: "index_orders_on_return_status"
    t.index ["shipment_status"], name: "index_orders_on_shipment_status"
    t.index ["shipping_address_id"], name: "index_orders_on_shipping_address_id"
    t.index ["status"], name: "index_orders_on_status"
  end

  create_table "payment_reconciliations", force: :cascade do |t|
    t.bigint "order_id", null: false
    t.bigint "payment_transaction_id"
    t.date "reconciliation_date", null: false
    t.decimal "expected_amount", precision: 10, scale: 2, null: false
    t.decimal "gateway_amount", precision: 10, scale: 2, default: "0.0", null: false
    t.decimal "gateway_fee", precision: 10, scale: 2, default: "0.0", null: false
    t.decimal "settlement_amount", precision: 10, scale: 2, default: "0.0", null: false
    t.string "status", default: "matched", null: false
    t.string "discrepancy_reason"
    t.text "notes"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["order_id"], name: "index_payment_reconciliations_on_order_id"
    t.index ["payment_transaction_id"], name: "index_payment_reconciliations_on_payment_transaction_id"
    t.index ["reconciliation_date"], name: "index_payment_reconciliations_on_reconciliation_date"
    t.index ["status"], name: "index_payment_reconciliations_on_status"
  end

  create_table "payment_transactions", force: :cascade do |t|
    t.string "transaction_number", null: false
    t.bigint "order_id", null: false
    t.bigint "account_id", null: false
    t.string "gateway", null: false
    t.string "gateway_order_id"
    t.string "gateway_payment_id"
    t.string "payment_method", null: false
    t.decimal "amount", precision: 10, scale: 2, null: false
    t.decimal "gateway_fee", precision: 10, scale: 2, default: "0.0", null: false
    t.string "currency", default: "INR", null: false
    t.string "status", default: "initiated", null: false
    t.string "idempotency_key"
    t.jsonb "gateway_response", default: {}, null: false
    t.datetime "verified_at"
    t.datetime "settled_at"
    t.string "settlement_reference"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_payment_transactions_on_account_id"
    t.index ["gateway_payment_id"], name: "index_payment_transactions_on_gateway_payment_id"
    t.index ["idempotency_key"], name: "index_payment_transactions_on_idempotency_key", unique: true, where: "(idempotency_key IS NOT NULL)"
    t.index ["order_id"], name: "index_payment_transactions_on_order_id"
    t.index ["status"], name: "index_payment_transactions_on_status"
    t.index ["transaction_number"], name: "index_payment_transactions_on_transaction_number", unique: true
  end

  create_table "product_features", force: :cascade do |t|
    t.bigint "product_id", null: false
    t.string "name"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["product_id"], name: "index_product_features_on_product_id"
  end

  create_table "product_includes", force: :cascade do |t|
    t.bigint "product_id", null: false
    t.string "item"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["product_id"], name: "index_product_includes_on_product_id"
  end

  create_table "product_slug_redirects", force: :cascade do |t|
    t.bigint "product_id", null: false
    t.string "old_slug", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["old_slug"], name: "index_product_slug_redirects_on_old_slug", unique: true
    t.index ["product_id"], name: "index_product_slug_redirects_on_product_id"
  end

  create_table "product_specifications", force: :cascade do |t|
    t.bigint "product_id", null: false
    t.string "key"
    t.string "value"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["product_id"], name: "index_product_specifications_on_product_id"
  end

  create_table "products", force: :cascade do |t|
    t.string "name", null: false
    t.string "slug", null: false
    t.string "sku", null: false
    t.text "description"
    t.text "features"
    t.string "material", null: false
    t.integer "pieces_count", null: false
    t.string "brand"
    t.boolean "is_featured", default: false
    t.boolean "is_new", default: false
    t.integer "views_count", default: 0
    t.bigint "subcategory_id", null: false
    t.decimal "tax_rate", precision: 5, scale: 2, default: "0.0", null: false
    t.boolean "active", default: true, null: false
    t.string "hsn_code", default: "69111010", null: false
    t.string "tax_category", default: "gst_standard", null: false
    t.boolean "tax_inclusive", default: false, null: false
    t.integer "processing_days", default: 1, null: false
    t.jsonb "tags", default: [], null: false
    t.datetime "deleted_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.decimal "rating_average", precision: 3, scale: 2, default: "0.0", null: false
    t.integer "reviews_count", default: 0, null: false
    t.virtual "search_vector", type: :tsvector, as: "((setweight(to_tsvector('simple'::regconfig, (COALESCE(name, ''::character varying))::text), 'A'::\"char\") || setweight(to_tsvector('simple'::regconfig, (((((COALESCE(brand, ''::character varying))::text || ' '::text) || (COALESCE(material, ''::character varying))::text) || ' '::text) || (COALESCE(sku, ''::character varying))::text)), 'B'::\"char\")) || setweight(to_tsvector('english'::regconfig, COALESCE(description, ''::text)), 'C'::\"char\"))", stored: true
    t.index ["active", "deleted_at", "is_featured", "created_at"], name: "index_products_on_listing"
    t.index ["active"], name: "index_products_on_active"
    t.index ["brand"], name: "index_products_on_brand_trgm", opclass: :gin_trgm_ops, using: :gin
    t.index ["deleted_at"], name: "index_products_on_deleted_at"
    t.index ["hsn_code"], name: "index_products_on_hsn_code"
    t.index ["is_featured"], name: "index_products_on_is_featured"
    t.index ["material"], name: "index_products_on_material_trgm", opclass: :gin_trgm_ops, using: :gin
    t.index ["name"], name: "index_products_on_name_trgm", opclass: :gin_trgm_ops, using: :gin
    t.index ["search_vector"], name: "index_products_on_generated_search_vector", using: :gin
    t.index ["sku"], name: "index_products_on_sku", unique: true
    t.index ["sku"], name: "index_products_on_sku_trgm", opclass: :gin_trgm_ops, using: :gin
    t.index ["slug"], name: "index_products_on_slug", unique: true
    t.index ["subcategory_id"], name: "index_products_on_subcategory_id"
  end

  create_table "recently_viewed_products", force: :cascade do |t|
    t.bigint "account_id"
    t.string "guest_token"
    t.bigint "product_id", null: false
    t.datetime "viewed_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "product_id"], name: "idx_recently_viewed_account_product", unique: true, where: "(account_id IS NOT NULL)"
    t.index ["account_id"], name: "index_recently_viewed_products_on_account_id"
    t.index ["guest_token", "product_id"], name: "idx_recently_viewed_guest_product", unique: true, where: "(guest_token IS NOT NULL)"
    t.index ["product_id"], name: "index_recently_viewed_products_on_product_id"
    t.index ["viewed_at"], name: "index_recently_viewed_products_on_viewed_at"
  end

  create_table "recommendation_sections", force: :cascade do |t|
    t.string "key", null: false
    t.string "title", null: false
    t.boolean "enabled", default: true, null: false
    t.integer "display_limit", default: 8, null: false
    t.integer "priority", default: 1, null: false
    t.boolean "show_on_home", default: true, null: false
    t.jsonb "manual_product_ids", default: [], null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["key"], name: "index_recommendation_sections_on_key", unique: true
  end

  create_table "refresh_tokens", force: :cascade do |t|
    t.string "tokenable_type", null: false
    t.bigint "tokenable_id", null: false
    t.string "token_digest", null: false
    t.string "replaced_by_digest"
    t.datetime "expires_at", null: false
    t.datetime "revoked_at"
    t.string "ip_address"
    t.string "user_agent"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["expires_at"], name: "index_refresh_tokens_on_expires_at"
    t.index ["token_digest"], name: "index_refresh_tokens_on_token_digest", unique: true
    t.index ["tokenable_type", "tokenable_id", "revoked_at"], name: "index_refresh_tokens_on_owner_and_revoked"
    t.index ["tokenable_type", "tokenable_id"], name: "index_refresh_tokens_on_tokenable"
  end

  create_table "refunds", force: :cascade do |t|
    t.string "refund_number", null: false
    t.bigint "order_id", null: false
    t.bigint "payment_transaction_id"
    t.bigint "return_request_id"
    t.decimal "amount", precision: 10, scale: 2, null: false
    t.string "reason", null: false
    t.string "status", default: "pending", null: false
    t.string "gateway_refund_id"
    t.jsonb "gateway_response", default: {}, null: false
    t.bigint "processed_by_id"
    t.datetime "processed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["order_id"], name: "index_refunds_on_order_id"
    t.index ["payment_transaction_id"], name: "index_refunds_on_payment_transaction_id"
    t.index ["processed_by_id"], name: "index_refunds_on_processed_by_id"
    t.index ["refund_number"], name: "index_refunds_on_refund_number", unique: true
    t.index ["return_request_id"], name: "index_refunds_on_return_request_id"
    t.index ["status"], name: "index_refunds_on_status"
    t.check_constraint "amount > 0::numeric", name: "check_refunds_amount_positive"
  end

  create_table "return_items", force: :cascade do |t|
    t.bigint "return_request_id", null: false
    t.bigint "order_item_id", null: false
    t.integer "quantity", null: false
    t.string "condition", default: "unopened", null: false
    t.string "disposition", default: "pending", null: false
    t.decimal "refund_amount", precision: 10, scale: 2, default: "0.0", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["order_item_id"], name: "index_return_items_on_order_item_id"
    t.index ["return_request_id"], name: "index_return_items_on_return_request_id"
  end

  create_table "return_requests", force: :cascade do |t|
    t.string "return_number", null: false
    t.bigint "order_id", null: false
    t.bigint "account_id", null: false
    t.string "reason", null: false
    t.text "comments"
    t.string "status", default: "requested", null: false
    t.string "inspection_status", default: "pending", null: false
    t.text "inspection_notes"
    t.decimal "refund_amount", precision: 10, scale: 2, default: "0.0", null: false
    t.bigint "reviewed_by_id"
    t.datetime "approved_at"
    t.datetime "received_at"
    t.datetime "inspected_at"
    t.datetime "refunded_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "sr_return_order_id"
    t.string "sr_return_shipment_id"
    t.string "return_awb_code"
    t.string "return_courier_name"
    t.datetime "return_pickup_booked_at"
    t.text "return_pickup_error"
    t.index ["account_id"], name: "index_return_requests_on_account_id"
    t.index ["order_id"], name: "index_return_requests_on_order_id"
    t.index ["return_awb_code"], name: "index_return_requests_on_return_awb_code"
    t.index ["return_number"], name: "index_return_requests_on_return_number", unique: true
    t.index ["reviewed_by_id"], name: "index_return_requests_on_reviewed_by_id"
    t.index ["sr_return_shipment_id"], name: "index_return_requests_on_sr_return_shipment_id"
    t.index ["status"], name: "index_return_requests_on_status"
  end

  create_table "reviews", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "product_id", null: false
    t.string "title"
    t.text "comment"
    t.integer "rating"
    t.boolean "verified", default: false
    t.boolean "hidden", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "product_id"], name: "index_reviews_on_account_id_and_product_id", unique: true
    t.index ["account_id"], name: "index_reviews_on_account_id"
    t.index ["product_id", "hidden", "created_at"], name: "index_reviews_on_product_visible_recent"
    t.index ["product_id"], name: "index_reviews_on_product_id"
  end

  create_table "rto_inspections", force: :cascade do |t|
    t.bigint "order_id", null: false
    t.bigint "shiprocket_shipment_id"
    t.bigint "admin_user_id"
    t.string "status", default: "pending_verification", null: false
    t.string "rto_reason"
    t.text "notes"
    t.jsonb "item_results", default: [], null: false
    t.datetime "verified_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["admin_user_id"], name: "index_rto_inspections_on_admin_user_id"
    t.index ["order_id"], name: "index_rto_inspections_on_order_id"
    t.index ["shiprocket_shipment_id"], name: "index_rto_inspections_on_shiprocket_shipment_id"
    t.index ["status"], name: "index_rto_inspections_on_status"
  end

  create_table "serviceable_pincodes", force: :cascade do |t|
    t.string "pincode", null: false
    t.string "city"
    t.string "state"
    t.boolean "serviceable", default: true, null: false
    t.boolean "cod_available", default: true, null: false
    t.string "courier_name"
    t.integer "min_delivery_days", default: 3, null: false
    t.integer "max_delivery_days", default: 6, null: false
    t.decimal "shipping_charge_override", precision: 10, scale: 2
    t.datetime "last_synced_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["pincode"], name: "index_serviceable_pincodes_on_pincode", unique: true
    t.index ["serviceable", "cod_available"], name: "index_serviceable_pincodes_on_serviceable_and_cod_available"
  end

  create_table "shipment_items", force: :cascade do |t|
    t.bigint "shipment_id", null: false
    t.bigint "order_item_id", null: false
    t.integer "quantity", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["order_item_id"], name: "index_shipment_items_on_order_item_id"
    t.index ["shipment_id", "order_item_id"], name: "index_shipment_items_on_shipment_id_and_order_item_id", unique: true
    t.index ["shipment_id"], name: "index_shipment_items_on_shipment_id"
  end

  create_table "shipment_tracking_events", force: :cascade do |t|
    t.bigint "order_id", null: false
    t.bigint "shiprocket_shipment_id", null: false
    t.string "awb_code"
    t.string "sr_status_code"
    t.string "sr_status", null: false
    t.string "normalized_status"
    t.text "description"
    t.string "location"
    t.datetime "event_time", null: false
    t.string "event_fingerprint", null: false
    t.string "source", default: "webhook", null: false
    t.jsonb "raw_payload", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["order_id", "event_time"], name: "idx_shipment_tracking_events_order_time"
    t.index ["order_id"], name: "index_shipment_tracking_events_on_order_id"
    t.index ["shiprocket_shipment_id", "event_fingerprint"], name: "idx_shipment_tracking_events_dedup", unique: true
    t.index ["shiprocket_shipment_id"], name: "index_shipment_tracking_events_on_shiprocket_shipment_id"
  end

  create_table "shipments", force: :cascade do |t|
    t.bigint "order_id", null: false
    t.string "shipment_number", null: false
    t.string "carrier", default: "shiprocket", null: false
    t.string "courier_name"
    t.string "awb_code"
    t.string "tracking_url"
    t.string "status", default: "pending", null: false
    t.bigint "shiprocket_shipment_id"
    t.integer "delivery_attempts", default: 0, null: false
    t.string "failed_reason"
    t.text "ndr_notes"
    t.datetime "shipped_at"
    t.datetime "delivered_at"
    t.datetime "rto_at"
    t.decimal "shipping_cost", precision: 10, scale: 2
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["awb_code"], name: "index_shipments_on_awb_code"
    t.index ["order_id"], name: "index_shipments_on_order_id"
    t.index ["shipment_number"], name: "index_shipments_on_shipment_number", unique: true
    t.index ["shiprocket_shipment_id"], name: "index_shipments_on_shiprocket_shipment_id"
    t.index ["status"], name: "index_shipments_on_status"
  end

  create_table "shiprocket_integration_logs", force: :cascade do |t|
    t.bigint "order_id"
    t.bigint "shiprocket_shipment_id"
    t.string "operation", null: false
    t.string "endpoint", null: false
    t.string "http_method", null: false
    t.integer "http_status"
    t.boolean "success", default: false, null: false
    t.integer "duration_ms"
    t.text "error_message"
    t.jsonb "request_summary", default: {}, null: false
    t.jsonb "response_summary", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_at"], name: "index_shiprocket_integration_logs_on_created_at"
    t.index ["operation"], name: "index_shiprocket_integration_logs_on_operation"
    t.index ["order_id"], name: "index_shiprocket_integration_logs_on_order_id"
    t.index ["shiprocket_shipment_id"], name: "index_shiprocket_integration_logs_on_shiprocket_shipment_id"
    t.index ["success"], name: "index_shiprocket_integration_logs_on_success"
  end

  create_table "shiprocket_shipments", force: :cascade do |t|
    t.bigint "order_id", null: false
    t.bigint "sr_order_id"
    t.bigint "sr_shipment_id"
    t.string "awb_code"
    t.integer "courier_company_id"
    t.string "courier_name"
    t.string "status"
    t.string "last_shiprocket_status"
    t.string "tracking_url"
    t.datetime "awb_assigned_at"
    t.string "pickup_status"
    t.datetime "pickup_scheduled_date"
    t.datetime "pickup_confirmed_at"
    t.string "pickup_token_number"
    t.text "pickup_error"
    t.datetime "picked_up_at"
    t.datetime "delivered_at"
    t.datetime "cancelled_at"
    t.datetime "rto_initiated_at"
    t.datetime "rto_delivered_at"
    t.string "rto_reason"
    t.datetime "rto_verified_at"
    t.text "rto_verification_notes"
    t.string "label_url"
    t.string "manifest_url"
    t.string "invoice_url"
    t.datetime "estimated_delivery_date"
    t.decimal "estimated_shipping_cost", precision: 10, scale: 2
    t.decimal "actual_shipping_cost", precision: 10, scale: 2
    t.text "last_error"
    t.datetime "last_event_at"
    t.datetime "last_synced_at"
    t.jsonb "raw_order_response"
    t.jsonb "raw_courier_response"
    t.jsonb "raw_tracking_response", default: {}, null: false
    t.jsonb "raw_pickup_response", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["awb_code"], name: "index_shiprocket_shipments_on_awb_code"
    t.index ["order_id"], name: "index_shiprocket_shipments_on_order_id"
    t.index ["pickup_status"], name: "index_shiprocket_shipments_on_pickup_status"
    t.index ["sr_order_id"], name: "index_shiprocket_shipments_on_sr_order_id"
    t.index ["sr_shipment_id"], name: "index_shiprocket_shipments_on_sr_shipment_id"
    t.index ["status"], name: "index_shiprocket_shipments_on_status"
  end

  create_table "solid_cable_messages", force: :cascade do |t|
    t.binary "channel", null: false
    t.binary "payload", null: false
    t.datetime "created_at", null: false
    t.bigint "channel_hash", null: false
    t.index ["channel"], name: "index_solid_cable_messages_on_channel"
    t.index ["channel_hash"], name: "index_solid_cable_messages_on_channel_hash"
    t.index ["created_at"], name: "index_solid_cable_messages_on_created_at"
  end

  create_table "solid_cache_entries", force: :cascade do |t|
    t.binary "key", null: false
    t.binary "value", null: false
    t.datetime "created_at", null: false
    t.bigint "key_hash", null: false
    t.integer "byte_size", null: false
    t.index ["byte_size"], name: "index_solid_cache_entries_on_byte_size"
    t.index ["key_hash", "byte_size"], name: "index_solid_cache_entries_on_key_hash_and_byte_size"
    t.index ["key_hash"], name: "index_solid_cache_entries_on_key_hash", unique: true
  end

  create_table "solid_queue_batch_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.bigint "batch_id", null: false
    t.datetime "created_at", null: false
    t.index ["batch_id"], name: "index_solid_queue_batch_executions_on_batch_id"
    t.index ["job_id"], name: "index_solid_queue_batch_executions_on_job_id", unique: true
  end

  create_table "solid_queue_batches", force: :cascade do |t|
    t.string "active_job_batch_id"
    t.string "description"
    t.text "on_finish"
    t.text "on_success"
    t.text "on_failure"
    t.text "metadata"
    t.integer "total_jobs", default: 0, null: false
    t.integer "completed_jobs", default: 0, null: false
    t.integer "failed_jobs", default: 0, null: false
    t.datetime "enqueued_at"
    t.datetime "finished_at"
    t.datetime "failed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["active_job_batch_id"], name: "index_solid_queue_batches_on_active_job_batch_id", unique: true
    t.index ["finished_at"], name: "index_solid_queue_batches_on_finished_at"
  end

  create_table "solid_queue_blocked_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.string "queue_name", null: false
    t.integer "priority", default: 0, null: false
    t.string "concurrency_key", null: false
    t.datetime "expires_at", null: false
    t.datetime "created_at", null: false
    t.index ["concurrency_key", "priority", "job_id"], name: "index_solid_queue_blocked_executions_for_release"
    t.index ["expires_at", "concurrency_key"], name: "index_solid_queue_blocked_executions_for_maintenance"
    t.index ["job_id"], name: "index_solid_queue_blocked_executions_on_job_id", unique: true
  end

  create_table "solid_queue_claimed_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.bigint "process_id"
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_claimed_executions_on_job_id", unique: true
    t.index ["process_id", "job_id"], name: "index_solid_queue_claimed_executions_on_process_id_and_job_id"
  end

  create_table "solid_queue_failed_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.text "error"
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_failed_executions_on_job_id", unique: true
  end

  create_table "solid_queue_jobs", force: :cascade do |t|
    t.string "queue_name", null: false
    t.string "class_name", null: false
    t.text "arguments"
    t.integer "priority", default: 0, null: false
    t.string "active_job_id"
    t.datetime "scheduled_at"
    t.datetime "finished_at"
    t.string "concurrency_key"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "batch_id"
    t.index ["active_job_id"], name: "index_solid_queue_jobs_on_active_job_id"
    t.index ["batch_id"], name: "index_solid_queue_jobs_on_batch_id"
    t.index ["class_name"], name: "index_solid_queue_jobs_on_class_name"
    t.index ["finished_at"], name: "index_solid_queue_jobs_on_finished_at"
    t.index ["queue_name", "finished_at"], name: "index_solid_queue_jobs_for_filtering"
    t.index ["scheduled_at", "finished_at"], name: "index_solid_queue_jobs_for_alerting"
  end

  create_table "solid_queue_pauses", force: :cascade do |t|
    t.string "queue_name", null: false
    t.datetime "created_at", null: false
    t.index ["queue_name"], name: "index_solid_queue_pauses_on_queue_name", unique: true
  end

  create_table "solid_queue_processes", force: :cascade do |t|
    t.string "kind", null: false
    t.datetime "last_heartbeat_at", null: false
    t.bigint "supervisor_id"
    t.integer "pid", null: false
    t.string "hostname"
    t.text "metadata"
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.index ["last_heartbeat_at"], name: "index_solid_queue_processes_on_last_heartbeat_at"
    t.index ["name", "supervisor_id"], name: "index_solid_queue_processes_on_name_and_supervisor_id", unique: true
    t.index ["supervisor_id"], name: "index_solid_queue_processes_on_supervisor_id"
  end

  create_table "solid_queue_ready_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.string "queue_name", null: false
    t.integer "priority", default: 0, null: false
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_ready_executions_on_job_id", unique: true
    t.index ["priority", "job_id"], name: "index_solid_queue_poll_all"
    t.index ["queue_name", "priority", "job_id"], name: "index_solid_queue_poll_by_queue"
  end

  create_table "solid_queue_recurring_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.string "task_key", null: false
    t.datetime "run_at", null: false
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_recurring_executions_on_job_id", unique: true
    t.index ["task_key", "run_at"], name: "index_solid_queue_recurring_executions_on_task_key_and_run_at", unique: true
  end

  create_table "solid_queue_recurring_tasks", force: :cascade do |t|
    t.string "key", null: false
    t.string "schedule", null: false
    t.string "command", limit: 2048
    t.string "class_name"
    t.text "arguments"
    t.string "queue_name"
    t.integer "priority", default: 0
    t.boolean "static", default: true, null: false
    t.text "description"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["key"], name: "index_solid_queue_recurring_tasks_on_key", unique: true
    t.index ["static"], name: "index_solid_queue_recurring_tasks_on_static"
  end

  create_table "solid_queue_scheduled_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.string "queue_name", null: false
    t.integer "priority", default: 0, null: false
    t.datetime "scheduled_at", null: false
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_scheduled_executions_on_job_id", unique: true
    t.index ["scheduled_at", "priority", "job_id"], name: "index_solid_queue_dispatch_all"
  end

  create_table "solid_queue_semaphores", force: :cascade do |t|
    t.string "key", null: false
    t.integer "value", default: 1, null: false
    t.datetime "expires_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["expires_at"], name: "index_solid_queue_semaphores_on_expires_at"
    t.index ["key", "value"], name: "index_solid_queue_semaphores_on_key_and_value"
    t.index ["key"], name: "index_solid_queue_semaphores_on_key", unique: true
  end

  create_table "stock_movements", force: :cascade do |t|
    t.bigint "variant_id", null: false
    t.bigint "product_id", null: false
    t.bigint "order_id"
    t.string "actor_type"
    t.bigint "actor_id"
    t.string "movement_type", null: false
    t.integer "quantity_change", null: false
    t.integer "previous_stock", null: false
    t.integer "new_stock", null: false
    t.string "reason", null: false
    t.jsonb "metadata", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["actor_type", "actor_id"], name: "index_stock_movements_on_actor_type_and_actor_id"
    t.index ["movement_type"], name: "index_stock_movements_on_movement_type"
    t.index ["order_id"], name: "index_stock_movements_on_order_id"
    t.index ["product_id"], name: "index_stock_movements_on_product_id"
    t.index ["variant_id", "created_at"], name: "index_stock_movements_on_variant_id_and_created_at"
    t.index ["variant_id"], name: "index_stock_movements_on_variant_id"
  end

  create_table "subcategories", force: :cascade do |t|
    t.string "name", null: false
    t.string "slug", null: false
    t.text "description"
    t.bigint "category_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["category_id"], name: "index_subcategories_on_category_id"
    t.index ["name"], name: "index_subcategories_on_name_trgm", opclass: :gin_trgm_ops, using: :gin
    t.index ["slug"], name: "index_subcategories_on_slug", unique: true
  end

  create_table "subscribes", force: :cascade do |t|
    t.string "email"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "confirmation_token"
    t.datetime "confirmation_sent_at"
    t.datetime "confirmed_at"
    t.string "unsubscribe_token"
    t.datetime "unsubscribed_at"
    t.index ["confirmation_token"], name: "index_subscribes_on_confirmation_token", unique: true
    t.index ["email"], name: "index_subscribes_on_email", unique: true
    t.index ["unsubscribe_token"], name: "index_subscribes_on_unsubscribe_token", unique: true
  end

  create_table "support_ticket_messages", force: :cascade do |t|
    t.bigint "support_ticket_id", null: false
    t.string "sender_type", null: false
    t.bigint "sender_id", null: false
    t.text "body", null: false
    t.boolean "internal_note", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["sender_type", "sender_id"], name: "index_support_ticket_messages_on_sender_type_and_sender_id"
    t.index ["support_ticket_id", "created_at"], name: "idx_on_support_ticket_id_created_at_0d70c2b287"
    t.index ["support_ticket_id"], name: "index_support_ticket_messages_on_support_ticket_id"
  end

  create_table "support_tickets", force: :cascade do |t|
    t.string "ticket_number", null: false
    t.bigint "account_id", null: false
    t.bigint "order_id"
    t.bigint "assigned_admin_id"
    t.string "category", null: false
    t.string "subject", null: false
    t.text "description", null: false
    t.string "status", default: "open", null: false
    t.string "priority", default: "normal", null: false
    t.datetime "first_responded_at"
    t.datetime "resolved_at"
    t.datetime "closed_at"
    t.integer "reopened_count", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_support_tickets_on_account_id"
    t.index ["assigned_admin_id"], name: "index_support_tickets_on_assigned_admin_id"
    t.index ["category"], name: "index_support_tickets_on_category"
    t.index ["order_id"], name: "index_support_tickets_on_order_id"
    t.index ["priority"], name: "index_support_tickets_on_priority"
    t.index ["status"], name: "index_support_tickets_on_status"
    t.index ["ticket_number"], name: "index_support_tickets_on_ticket_number", unique: true
  end

  create_table "variants", force: :cascade do |t|
    t.bigint "product_id", null: false
    t.string "sku", null: false
    t.string "barcode"
    t.string "size"
    t.string "color"
    t.decimal "price", precision: 10, scale: 2, null: false
    t.decimal "original_price", precision: 10, scale: 2
    t.decimal "cost_price", precision: 10, scale: 2
    t.integer "discount_percentage", default: 0
    t.integer "stock_quantity", default: 0, null: false
    t.integer "reserved_quantity", default: 0, null: false
    t.integer "low_stock_threshold", default: 5, null: false
    t.integer "reorder_threshold", default: 10, null: false
    t.decimal "length"
    t.decimal "breadth"
    t.decimal "height"
    t.decimal "weight"
    t.datetime "deleted_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["barcode"], name: "index_variants_on_barcode", unique: true, where: "((barcode IS NOT NULL) AND ((barcode)::text <> ''::text))"
    t.index ["deleted_at"], name: "index_variants_on_deleted_at"
    t.index ["product_id"], name: "index_variants_on_product_id"
    t.index ["sku"], name: "index_variants_on_sku", unique: true
    t.check_constraint "price >= 0::numeric", name: "check_variants_price_non_negative"
    t.check_constraint "reserved_quantity >= 0", name: "check_variants_reserved_non_negative"
    t.check_constraint "stock_quantity >= 0", name: "check_variants_stock_non_negative"
    t.check_constraint "stock_quantity >= reserved_quantity", name: "check_variants_stock_gte_reserved"
  end

  create_table "webhook_events", force: :cascade do |t|
    t.string "provider", null: false
    t.string "event_key", null: false
    t.string "event_type"
    t.string "status", default: "received", null: false
    t.jsonb "payload", default: {}, null: false
    t.text "error_message"
    t.datetime "processed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["provider", "event_key"], name: "index_webhook_events_on_provider_and_event_key", unique: true
    t.index ["status"], name: "index_webhook_events_on_status"
  end

  add_foreign_key "abandoned_cart_events", "accounts"
  add_foreign_key "abandoned_cart_events", "carts"
  add_foreign_key "abandoned_cart_events", "orders", column: "recovered_order_id"
  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "addresses", "accounts"
  add_foreign_key "admin_login_histories", "admin_users"
  add_foreign_key "cart_items", "carts"
  add_foreign_key "cart_items", "products"
  add_foreign_key "cart_items", "variants"
  add_foreign_key "carts", "accounts"
  add_foreign_key "cod_collections", "orders"
  add_foreign_key "credit_notes", "orders"
  add_foreign_key "credit_notes", "refunds"
  add_foreign_key "credit_notes", "return_requests"
  add_foreign_key "inventory_alerts", "variants"
  add_foreign_key "inventory_reservations", "accounts"
  add_foreign_key "inventory_reservations", "orders"
  add_foreign_key "inventory_reservations", "variants"
  add_foreign_key "marketing_campaigns", "offers"
  add_foreign_key "ndr_records", "admin_users", column: "submitted_by_id"
  add_foreign_key "ndr_records", "orders"
  add_foreign_key "ndr_records", "shiprocket_shipments"
  add_foreign_key "notification_delivery_logs", "accounts"
  add_foreign_key "notification_delivery_logs", "notifications"
  add_foreign_key "notification_preferences", "accounts"
  add_foreign_key "notifications", "accounts"
  add_foreign_key "offer_usages", "accounts"
  add_foreign_key "offer_usages", "offers"
  add_foreign_key "offer_usages", "orders"
  add_foreign_key "order_activities", "orders"
  add_foreign_key "order_items", "orders"
  add_foreign_key "order_items", "products"
  add_foreign_key "order_items", "variants"
  add_foreign_key "order_statuses", "orders"
  add_foreign_key "orders", "accounts"
  add_foreign_key "orders", "addresses", column: "billing_address_id"
  add_foreign_key "orders", "addresses", column: "shipping_address_id"
  add_foreign_key "orders", "offers"
  add_foreign_key "payment_reconciliations", "orders"
  add_foreign_key "payment_reconciliations", "payment_transactions"
  add_foreign_key "payment_transactions", "accounts"
  add_foreign_key "payment_transactions", "orders"
  add_foreign_key "product_features", "products"
  add_foreign_key "product_includes", "products"
  add_foreign_key "product_slug_redirects", "products"
  add_foreign_key "product_specifications", "products"
  add_foreign_key "products", "subcategories"
  add_foreign_key "recently_viewed_products", "accounts"
  add_foreign_key "recently_viewed_products", "products"
  add_foreign_key "refunds", "admin_users", column: "processed_by_id"
  add_foreign_key "refunds", "orders"
  add_foreign_key "refunds", "payment_transactions"
  add_foreign_key "refunds", "return_requests"
  add_foreign_key "return_items", "order_items"
  add_foreign_key "return_items", "return_requests"
  add_foreign_key "return_requests", "accounts"
  add_foreign_key "return_requests", "admin_users", column: "reviewed_by_id"
  add_foreign_key "return_requests", "orders"
  add_foreign_key "reviews", "accounts"
  add_foreign_key "reviews", "products"
  add_foreign_key "rto_inspections", "admin_users"
  add_foreign_key "rto_inspections", "orders"
  add_foreign_key "rto_inspections", "shiprocket_shipments"
  add_foreign_key "shipment_items", "order_items"
  add_foreign_key "shipment_items", "shipments"
  add_foreign_key "shipment_tracking_events", "orders"
  add_foreign_key "shipment_tracking_events", "shiprocket_shipments"
  add_foreign_key "shipments", "orders"
  add_foreign_key "shipments", "shiprocket_shipments"
  add_foreign_key "shiprocket_integration_logs", "orders"
  add_foreign_key "shiprocket_integration_logs", "shiprocket_shipments"
  add_foreign_key "shiprocket_shipments", "orders"
  add_foreign_key "solid_queue_batch_executions", "solid_queue_batches", column: "batch_id", on_delete: :cascade
  add_foreign_key "solid_queue_batch_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_blocked_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_claimed_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_failed_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_ready_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_recurring_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_scheduled_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "stock_movements", "orders"
  add_foreign_key "stock_movements", "products"
  add_foreign_key "stock_movements", "variants"
  add_foreign_key "subcategories", "categories"
  add_foreign_key "support_ticket_messages", "support_tickets"
  add_foreign_key "support_tickets", "accounts"
  add_foreign_key "support_tickets", "admin_users", column: "assigned_admin_id"
  add_foreign_key "support_tickets", "orders"
  add_foreign_key "variants", "products"
end
