# Ceramicry REST API Reference (v1)

Base URL: `/api/v1`. Every request that needs a signed-in customer sends `Authorization: Bearer <access token>`
(the old `Token:` header is no longer accepted).

## Response envelope

```json
{ "success": true,  "data": { }, "message": "optional", "meta": { "pagination": { "current_page": 1, "total_pages": 3, "total_count": 25, "per_page": 10 } } }
{ "success": false, "errors": [ { "code": "insufficient_stock", "message": "Only 2 unit(s) available", "field": "qty" } ] }
```

`code` is stable and safe to branch on in the storefront; `message` is safe to show to customers.

## Session

| Method | Path | Notes |
| --- | --- | --- |
| POST | `/signup` | `{ account: { full_name, email, password, password_confirmation } }` -> `data: { token, refresh_token, expires_in, user }`. Sends a 6-digit email verification code. |
| POST | `/login` | `{ email, password, guest_token? }`. 10 failed attempts lock the account progressively (1, 2, 4 ... 60 min). |
| POST | `/refresh` | `{ refresh_token }` -> new access + refresh token (rotation, 30-second race grace, replay of an old token ends all sessions). |
| POST | `/logout` | `{ refresh_token }` |
| POST | `/cable_ticket` | 60-second ticket for `wss://.../cable?ticket=...` |
| POST | `/email_verification` | Resend verification code (1 per minute). |
| POST | `/email_verification/confirm` | `{ otp }` |
| POST | `/forgot_password`, `/otp_confirmation`, `/reset_user_password` | Same response whether or not the email exists. |
| POST | `/change_password` | Returns fresh tokens; all other sessions are revoked. |

Access tokens live 15 minutes; refresh tokens 30 days (renewed on every refresh).

## Profile & addresses

`GET/PATCH/DELETE /profile` (DELETE anonymises the account; needs `password`), `GET /account/export_data`,
`POST /account/request_deletion`, `GET/POST /addresses`, `GET/PATCH/DELETE /addresses/:id`.
Addresses accept optional `gstin` + `company_name` (validated, GSTIN state must match the address state).
Deleting an address used by past orders archives it instead.

## Catalogue

- `GET /products` — filters `search, category, subcategory, material, brand, min_price, max_price, in_stock, min_rating`, `sort_by=featured|newest|popular|top_rated|low_to_high|high_to_low`, `page`, `per_page (<=48)`. Returns compact product cards.
- `GET /products/:slug` — full product. A renamed product answers `301` with `errors[0].field` = the new slug.
- `GET /products/suggestions?q=`, `GET /products/facets`, `GET /products/similar_product?product_slug=`
- `GET /products/:slug/reviews` (paginated, `meta.summary` has average + distribution)
- `POST /products/:slug/reviews` — JSON or multipart with `review[images][]` (max 5 photos). `verified` is true only for delivered purchases.
- `GET /categories`, `GET /categories/:slug`, `GET /categories/:slug/subcategories`, `GET /all_subcategory`
- `GET /recently_viewed`, `POST /recently_viewed`, `DELETE /recently_viewed`, `GET /recommendations`
- `GET /serviceability/check?pincode=&product_slug=&cod=`

## Cart & coupons

`GET /cart`, `POST /cart/items { product_slug, variant_id, qty }`, `PATCH /cart/items/:id { qty }`, `DELETE /cart/items/:id`,
`POST /cart/coupon { code }`, `DELETE /cart/coupon`. The cart response includes live prices, the saved coupon's state and a
`pricing` block (subtotal, discounts, GST, shipping, `amount_to_free_shipping`).
`GET /offers` lists only coupons this customer can use (private codes can still be typed in).

## Checkout & orders

- `POST /orders/order_review { shipping_address_id, billing_address_id, payment_method }` — the only source of totals for the storefront; includes `estimated_delivery` and `estimated_delivery_label`.
- `POST /orders/checkout` — send an `Idempotency-Key` header; a retry with the same key returns the same order.
  COD: stock deducted, cart cleared. Online: stock held for 15 minutes, the cart stays until payment succeeds; response `data.payment.payment_session_id` for Cashfree. The same unpaid cart is resumed instead of creating a new order.
- `POST /payments/cashfree_return { order_id, token }`, `GET /payments/verify_payment/:order_number`
- `GET /orders`, `GET /orders/:order_number`, `GET /orders/:order_number/track`
- `PATCH /orders/:order_number/cancel` (prepaid orders are refunded automatically), `POST /orders/:order_number/cancel_items`
- `POST /orders/:order_number/request_return { reason, items?, notes?, images? }` — creates a return request only; the order becomes `returned` when the warehouse receives it (admin).
- `POST /orders/:order_number/retry_payment`, `POST /orders/:order_number/reorder`, `POST /orders/:order_number/add_notes`
- `GET /orders/:order_number/invoice` — available once the order is shipped (GST time of supply); before that `404 invoice_not_ready`.
- `GET /returns`, `POST /returns`, `GET /returns/:return_number`, `GET /returns/:return_number/credit_note`

## Support, notifications, marketing

`/support/tickets` (+ `/reply`, `/reopen`), `/support/metadata`, `/notifications` (+ `/read`, `/mark_all_read`, `/preferences`),
`/marketing/campaigns`, `/marketing/campaigns/:slug/track_click`, `/marketing/recover_cart/:token`, `/config/public`,
`/legal_pages/:slug`, `POST /contact`, `POST /subscribes`, `POST /subscribes/confirm { token }`, `POST /subscribes/unsubscribe { token }`.

## Webhooks & feeds (outside /api/v1)

- `POST /api/payments/cashfree_webhook` and `POST /api/shiprocket/webhook` (original URLs kept; also under `/api/v1`).
- `GET /sitemap.xml`, `GET /feeds/google_merchant.xml`
- `GET /up` (load balancer), `GET /api/v1/health` (details only with `X-Health-Token: $HEALTH_CHECK_TOKEN`).
