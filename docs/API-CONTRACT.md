# MBWAY.PRO API Contract — Initial

All endpoints are versioned under /api/v1. Responses are MBWAY.PRO domain objects. Never expose provider names, provider account labels, internal routing decisions, upstream references or upstream error messages to merchant clients.

## Public / auth

- POST /api/v1/auth/register
- POST /api/v1/auth/login (or Supabase Auth flow)
- GET /api/v1/me
- POST /api/v1/merchants
- PATCH /api/v1/merchants/me/profile
- GET /api/v1/merchants/me/onboarding
- POST /api/v1/merchants/me/reservations/quote
- POST /api/v1/merchants/me/reservations
- GET /api/v1/merchants/me/reservations/:id
- GET /api/v1/merchants/me/dashboard
- GET /api/v1/merchants/me/transactions
- GET /api/v1/merchants/me/api-keys
- POST /api/v1/merchants/me/api-keys (ACTIVE only)
- POST /api/v1/merchants/me/api-keys/:id/revoke

## Merchant payment API

- POST /api/v1/payments
- GET /api/v1/payments/:id
- POST /api/v1/webhooks/merchant-endpoints (merchant registers their own callback URL)
- GET /api/v1/events

Merchant request example:
{
  "method": "card",
  "amount": 125.00,
  "currency": "EUR",
  "customer": { "name": "Example Customer", "email": "customer@example.test" },
  "reference": "ORDER-1001",
  "metadata": { "order": "1001" }
}

The response contains an MBWAY.PRO payment ID, status, amount, currency and customer-facing next action. It must not contain provider, account, route, upstream transaction ID or upstream fees.

## Admin-only

- GET /api/v1/admin/providers/catalog
- GET /api/v1/admin/provider-connections
- POST /api/v1/admin/provider-connections
- POST /api/v1/admin/provider-connections/:id/validate
- POST /api/v1/admin/provider-connections/:id/refresh
- POST /api/v1/admin/provider-connections/:id/disable
- GET /api/v1/admin/provider-connections/:id/status
- GET /api/v1/admin/routing/policies
- POST /api/v1/admin/routing/policies
- PATCH /api/v1/admin/routing/policies/:id
- GET /api/v1/admin/routing/merchants/:merchantId
- PUT /api/v1/admin/routing/merchants/:merchantId/overrides
- POST /api/v1/admin/merchants/:merchantId/activate
- POST /api/v1/admin/merchants/:merchantId/suspend
- GET /api/v1/admin/reservations
- GET /api/v1/admin/reconciliation
- GET /api/v1/admin/audit-logs

## Webhooks

- POST /api/v1/webhooks/providers/:adapterKey
- POST /api/v1/webhooks/reservations/misticpay

Provider webhook routes are server-to-server only. Store raw payload securely with retention controls, verify signatures where available, deduplicate and enqueue processing. If signature verification is not supported by a provider, fetch the transaction status through the provider API before applying any financial state change.

## API rules

- Require authentication and RBAC.
- Require idempotency for payment and reservation creation.
- Validate amount > 0, supported currency and merchant limits.
- Use integer minor units or PostgreSQL numeric; never floating point for money.
- Return generic error codes to merchants.
- Keep detailed provider diagnostics in restricted internal logs.
- Use correlation IDs on all requests.
- Rate-limit auth, onboarding, checkout and payment endpoints.
- Never return secrets, internal provider IDs or routing metadata.
