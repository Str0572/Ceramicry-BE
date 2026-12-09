# Ceramicry REST API Reference (v1 / Current)

Base URL: `/api`

## Discovery & Catalog
- `GET /api/products` — Search (`pg_trgm` + full-text), filter (`category`, `subcategory`, `material`, `brand`, `min_price`, `max_price`, `in_stock`, `min_rating`), sort, paginate.
- `GET /api/products/suggestions?q=...` — Typeahead suggestions.
- `GET /api/products/facets` — Dynamic material/brand/price facets.
- `GET /api/recently_viewed?limit=12&guest_token=...` — Fetch available recently viewed products.
- `POST /api/recently_viewed` — Record product view `{ product_slug, guest_token }`.
- `DELETE /api/recently_viewed` — Clear browsing history.
- `GET /api/recommendations?home=true` | `?product_slug=...&type=related|similar|frequently_bought_together|customers_also_viewed|popular|trending|recently_viewed|category_based|best_selling`

## Serviceability & Cart
- `GET /api/serviceability/check?pincode=110001&product_slug=...&cod=true` — Returns serviceability, COD flag, courier name, estimated delivery window, and `source` (`shiprocket_live` | `configured_pincode` | `standard_rule`).
- `GET /api/cart`, `POST /api/cart/add_item`, `PATCH /api/cart/update_item`, `DELETE /api/cart/remove_item`
- `GET /api/offers`, `GET /api/offers/available`, `POST /api/offers/:code/apply`

## Checkout, Orders, Returns & Invoices
- `POST /api/orders/order_review` — Server-calculated subtotal, GST breakup (`cgst_amount`, `sgst_amount`, `igst_amount`, `gst_type`, `place_of_supply`), shipping, coupon & automatic discounts, total.
- `POST /api/orders/checkout` — Atomic stock reservation (online) or deduction (COD), GST computation, invoice allocation.
- `POST /api/orders/:order_number/reorder` — `{ order_item_ids?: [...] }` -> Re-adds eligible items at current prices; reports `price_changes` and `unavailable_items`.
- `POST /api/orders/:order_number/cancel_items` — `{ items: [{ order_item_id, quantity }], reason }`.
- `GET /api/orders/:order_number/invoice` — Downloads PDF Tax Invoice.
- `GET /api/returns`, `POST /api/returns`, `GET /api/returns/:return_number`, `GET /api/returns/:return_number/credit_note`

## Support, Notifications, Marketing & Compliance
- `GET /api/support/tickets`, `POST /api/support/tickets`, `GET /api/support/tickets/:ticket_number`, `POST /api/support/tickets/:ticket_number/reply`, `POST /api/support/tickets/:ticket_number/reopen`
- `GET /api/notifications`, `PATCH /api/notifications/:id/read`, `POST /api/notifications/mark_all_read`, `DELETE /api/notifications/:id`
- `GET /api/notifications/preferences`, `PATCH /api/notifications/preferences`
- `GET /api/marketing/campaigns`, `POST /api/marketing/campaigns/:slug/track_click`, `GET /api/marketing/recover_cart/:token`
- `GET /api/config/public`, `GET /api/legal_pages/:slug`
- `GET /api/account/export_data`, `POST /api/account/request_deletion`
- `GET /api/health`
