# MBWAY.PRO ↔ XPAY — API and Webhook Contract

This contract describes the integration required for the first production release. Existing XPAY endpoints are identified separately from proposed platform endpoints.

## 1. Credential model

### XPAY platform Store keys
MBWAY.PRO backend holds one XPAY API key for each internal SIBS Store:
- XPAY_STORE_KEY_SIBS_D0_LIMITED
- XPAY_STORE_KEY_SIBS_D0_UNLIMITED
- XPAY_STORE_KEY_SIBS_D3_UNLIMITED

The keys are selected only from the verified license product mapping. Never accept an XPAY key, Store ID or tier-to-Store override from merchant input.

### MBWAY.PRO account keys
Each license instance receives a different MBWAY.PRO key. Recommended format: mbw_live_ + cryptographically random bytes. Store HMAC-SHA-256(key, server-side pepper) or a suitable password-grade hash; persist prefix, scopes, status, created_at, last_used_at, revoked_at and license_instance_id. Show full key only once. Rotation issues a new key and revokes the old one.

The MBWAY key is resolved before any XPAY request. It is not forwarded to XPAY.

## 2. Existing XPAY checkout API (observed in current source)
Current XPAY route:
- POST /api/v1/checkout/session
- GET /api/v1/checkout/session/:sessionId
- POST /api/v1/checkout/initiate

The create-session endpoint currently authenticates with a Store API key (x-api-key or Bearer), accepts amount as integer minor units, currency, reference, customerEmail and metadata, and returns sessionId, checkoutUrl, reference, expiry and enabled payment methods. The session-initiation endpoint is used by the hosted checkout to start the chosen method.

This is an existing merchant checkout contract, not yet a dedicated MBWAY platform contract. Before using it for license sales, XPAY must verify the purchase Store and ensure MBWAY.PRO has the correct Store key and webhook delivery configured.

## 3. Purchase Store separation
Do not automatically charge MBWAY.PRO license fees through one of the three SIBS merchant-processing Stores. Prefer a separate XPAY Store belonging to the MBWAY.PRO platform merchant for license sales, with its own key and webhook. If XPAY confirms that one existing Store is explicitly designated for license sales, document that decision and use it. No live purchase is enabled until this is confirmed.

## 4. License purchase request
MBWAY backend creates the order locally first. It calculates price and currency from its own catalog and sends:
{
  "amount": 12345,
  "currency": "EUR",
  "reference": "MBP-ORDER-<opaque-order-id>",
  "customerEmail": "merchant@example.com",
  "metadata": {
    "integration": "MBWAY.PRO",
    "purpose": "LICENSE_PURCHASE",
    "mbway_order_id": "<order-uuid>",
    "order_version": 1
  }
}
The exact XPAY amount convention is integer minor units. Validate currency exponent before converting. Never use JavaScript floating-point for final monetary arithmetic.

The XPAY response must be persisted with session ID, checkout URL, expiry and reference. The browser receives only the checkout URL and MBWAY order status, not Store ID or API key.

## 5. Webhook contract
Preferred event payload:
{
  "id": "evt_<unique>",
  "type": "payment.succeeded",
  "created_at": "2026-12-11T12:00:00.000Z",
  "data": {
    "payment_id": "<xpay-transaction-id>",
    "session_id": "<xpay-session-id>",
    "reference": "MBP-ORDER-<opaque-order-id>",
    "amount": 12345,
    "currency": "EUR",
    "status": "succeeded",
    "metadata": {
      "integration": "MBWAY.PRO",
      "purpose": "LICENSE_PURCHASE",
      "mbway_order_id": "<order-uuid>"
    }
  }
}

Authentication must use a timestamped HMAC over the exact raw body or asymmetric signature. The actual XPAY webhook dispatcher and signature format must be confirmed from code before implementation. If it cannot sign outbound events yet, implement a platform webhook signer and event delivery queue in XPAY; do not trust unsigned public callbacks.

MBWAY processing:
1. Verify signature and timestamp/replay window.
2. Persist raw event in a restricted inbox with unique event ID.
3. Return 2xx after durable persistence.
4. Validate order reference, amount, currency, final status and expected purchase purpose.
5. Fetch authoritative XPAY payment/session status server-to-server if needed.
6. In one database transaction, mark order paid and provision each item quantity into separate license instances.
7. Create virtual account references and MBWAY account-key hashes.
8. Record event outcome and audit entry.
9. Duplicate events return 2xx and do not repeat side effects.

The frontend return route only polls MBWAY order status. It never confirms payment.

## 6. Provisioning and account API keys
For every order item quantity N, create N license instances. Each gets:
- internal UUID
- unique random account reference
- product code
- fixed internal XPAY Store mapping
- merchant ID
- status
- one account API key hash/prefix
- scopes and timestamps

The actual XPAY Store key remains in MBWAY backend secret configuration. The merchant API key is used against MBWAY.PRO API in the later end-customer processing release. During the license-only release, show the key as "preparada para integração" only if the corresponding proxy endpoints are not yet enabled; never claim payments can be processed before they are live.

## 7. Merchant payment API — future release
Proposed MBWAY endpoint:
POST /api/v1/accounts/:accountReference/payments
Headers: Authorization: Bearer mbw_live_..., Idempotency-Key: ...
Body includes method, amount_minor, currency, customer details, merchant_reference and metadata.

The MBWAY backend resolves the key to one account/license, validates method/limits/status and proxies using the matching XPAY Store key. Store selection is not a body field. This endpoint is disabled until end-customer payment processing is separately implemented and tested.

## 8. Payout data and manual release
XPAY remains source of truth for transactions and settlement movements. MBWAY.PRO stores merchant beneficiary destinations and manual payout batches. A payout forecast is not proof of settled funds.

Required XPAY read model fields: movement_id, transaction_id, merchant/store correlation, currency, gross_minor, fee_minor, net_minor, expected_available_at, settlement_status, reversal/dispute status and source_updated_at. Use stable source IDs and incremental sync cursor.

Manual batches are MBWAY.PRO-only in this phase. No XPAY payout API is called. Mark paid only after an operator records an external transfer reference and exact matching amount/currency.

## 9. Operational configuration
- XPAY_PLATFORM_API_BASE_URL
- XPAY_LICENSE_SALES_STORE_KEY (separate purchase Store, if confirmed)
- XPAY_STORE_KEY_SIBS_D0_LIMITED
- XPAY_STORE_KEY_SIBS_D0_UNLIMITED
- XPAY_STORE_KEY_SIBS_D3_UNLIMITED
- XPAY_PLATFORM_WEBHOOK_SECRET
- MBWAY_ACCOUNT_API_KEY_PEPPER
- MBWAY_BENEFICIARY_ENCRYPTION_KEY

All values are configured in deployment secret settings, not committed to Git. Use distinct test/live credentials and fail closed when missing.

## 10. Release gates
Do not activate production integration until:
- MBWAY.PRO platform merchant and purchase Store are confirmed in XPAY.
- Three tier Store IDs and ownership are confirmed.
- One key per Store has been created and tested without financial movement.
- Webhook signature/delivery/retry behavior is verified.
- XPAY session status endpoint returns authoritative final state.
- MBWAY database migration has been applied to the correct Supabase project and RLS verified.
- A test purchase can be reconciled end-to-end without activating twice.
