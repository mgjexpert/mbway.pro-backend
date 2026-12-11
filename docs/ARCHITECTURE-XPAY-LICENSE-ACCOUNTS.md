# MBWAY.PRO ↔ XPAY — License Accounts Architecture

Status: approved target architecture; implementation must be verified against the connected production database before migrations.
Scope: license acquisition, license instances, merchant-scoped virtual accounts and API credentials. Merchant end-customer payment processing is a later release.

## 1. System boundaries

### MBWAY.PRO owns
- Merchant identity, membership, onboarding and commercial profile.
- License catalog, price, currency, terms, quantity and order lifecycle.
- License instances and virtual account references.
- Merchant-facing API credentials issued per license account.
- Merchant-visible license/account status and API documentation.
- Beneficiary payout instructions and payout forecast presentation.
- Master Admin approval, batching and manual payout status recording.
- Audit trail for all commercial and payout administration actions.

### XPAY Master owns
- The MBWAY.PRO platform merchant identity.
- Three internal XPAY Stores, one per SIBS license tier.
- One XPAY API key per internal Store, scoped to that Store.
- Provider credentials, routing, Stripe and financial processing.
- Checkout sessions/payment intents for MBWAY.PRO license purchases only if a dedicated license-sale Store and its contract are separately confirmed; the existing MBWAY.PRO billing rail remains independent until then.
- Payment transaction source of truth and signed/authenticated event delivery.
- Provider settlement/transaction data supplied to MBWAY.PRO for payout forecasts when the data contract supports it.

MBWAY.PRO must not expose XPAY Store IDs, XPAY API keys, provider identifiers, provider credentials, upstream routing data or internal provider errors to merchants.

## 2. Internal Store mapping

| License code | Product label | XPAY Store ID |
|---|---|---|
| SIBS_D0_LIMITED | SIBS - D0 Limited | af60db26-8906-499d-a4a8-34f58a91464e |
| SIBS_D0_UNLIMITED | SIBS - D0 Unlimited | 584551c4-2e11-4a8a-a8f3-d3ebe0e6a6e8 |
| SIBS_D3_UNLIMITED | SIBS - D3 Unlimited | 6cb3b412-058f-452a-9c4a-24174b4bf005 |

The Store mapping is server-side configuration. Never accept a Store ID from a merchant/browser as an authority for routing.

Commercial claims to validate with the provider:
- D0 Limited: EUR 200/day D0 and no D3 limit.
- D0 Unlimited: no configured volume limit.
- D3 Unlimited: no configured volume limit, D3 settlement.
Do not activate or advertise these claims until Store configuration and provider terms have been verified.

## 3. Two credential layers — never confuse them

### A. XPAY Store API keys (platform secrets)
MBWAY.PRO has one XPAY API key per internal Store. These credentials belong to the MBWAY.PRO server environment/secret manager, never to a merchant and never to browser code.

Recommended configuration names:
- XPAY_PLATFORM_API_BASE_URL
- XPAY_STORE_KEY_SIBS_D0_LIMITED
- XPAY_STORE_KEY_SIBS_D0_UNLIMITED
- XPAY_STORE_KEY_SIBS_D3_UNLIMITED
- XPAY_PLATFORM_WEBHOOK_SECRET (or asymmetric signing configuration)
- XPAY_PLATFORM_CLIENT_ID (if the XPAY contract requires a platform client identity)

The raw keys must never be committed, logged, returned by APIs or stored in plaintext in Supabase. Store ID and credential mapping must be controlled by the backend.

### B. MBWAY.PRO merchant account API keys
Each acquired license instance receives its own MBWAY.PRO API key. The key is scoped to exactly one virtual account/license instance. It is shown once at issuance, then only a prefix is visible; store only a strong hash (SHA-256 with a dedicated pepper or HMAC-SHA-256), plus key metadata.

The MBWAY.PRO API key is not an XPAY key. It authorizes a merchant to call MBWAY.PRO. MBWAY.PRO resolves the key to merchant_id + license_instance_id + product_code + fixed internal Store mapping, then proxies to XPAY using the corresponding Store key.

A future license can be revoked without rotating another license's key. Multiple licenses of the same tier each receive distinct MBWAY.PRO keys even though they map to the same XPAY Store.

## 4. Purchase model and cardinality

A merchant can buy any supported quantity/composition, e.g. A, A+A, A+B, A+A+B.

Required relations:
- Merchant 1:N Orders
- Order 1:N Order Items
- Order Item 1:N License Instances (quantity expansion)
- License Instance 1:1 Virtual Payment Account
- License Instance 1:1 Merchant API Key (one active key after owner claim; rotation creates key history)
- License Product N:1 Internal Route/Store mapping

Each purchased unit becomes a separate license instance. Do not use order_id as a unique key on licenses. Use unique order_item_id + unit_index (or an idempotent source_item_key) to prevent duplicates while allowing quantity > 1.

The account reference is a random, unique, non-sequential public identifier, e.g. SIBS 482731. It is not a bank account, wallet balance or ledger. Use an internal UUID as the primary key and a unique reference for display and API correlation.

## 5. Payment purchase flow

1. Merchant selects one or more catalog products and quantities.
2. MBWAY.PRO backend reads active catalog prices and terms; browser-supplied prices are ignored.
3. Backend creates an order and item snapshots with a stable order reference.
4. Backend creates the purchase payment using the configured license-billing rail. MisticPay PIX is the currently implemented path; manual IBAN/USDT require independent confirmation. XPAY license collection is pending a confirmed dedicated purchase Store and verified contract. Never assume any A/B/C processing Store is the billing Store.
5. The billing rail returns a session/payment reference. MBWAY.PRO stores it against the order.
6. The billing rail delivers an authenticated event, or the admin records independent evidence for a manual payment. Verify the actual provider contract; do not trust browser redirects or unauthenticated status.
7. MBWAY.PRO verifies authenticity, deduplicates event ID, fetches payment status server-to-server when required, and validates reference, amount, currency and final paid status.
8. A single database transaction marks the order paid and expands each quantity into license instances and virtual account references.
9. The authenticated merchant owner claims or rotates an API key for each active license account; generate the raw secret only within this synchronous response, store its hash only, and never issue plaintext keys in an unattended webhook.
10. A reconciliation job/admin action retries missed event processing without duplicate licenses.

The browser return URL is informational only and can never activate an order.

## 6. Merchant API routing (future end-customer processing phase)

This is intentionally specified for compatibility but is outside the current implementation scope.

- Merchant sends its MBWAY.PRO account API key.
- MBWAY.PRO hashes/resolves it and loads the associated active license instance.
- Backend validates merchant ownership, license status, method entitlement, limits, currency and amount.
- Backend resolves the fixed product → XPAY Store mapping.
- Backend calls XPAY with the corresponding platform Store API key.
- Request metadata must include immutable correlation identifiers: mbway_request_id, merchant_id, license_instance_id, account_reference, order/reference supplied by merchant.
- XPAY response is normalized to an MBWAY.PRO DTO; never expose upstream provider identifiers or secrets.
- Webhook status is correlated back to the license instance and merchant; merchant callback delivery is separately authenticated, retried and deduplicated.

No merchant may override Store ID, provider, routing rules or XPAY credentials.

## 7. License lifecycle

Recommended states:
- PENDING_PAYMENT: order not paid; no active account/key.
- ACTIVE: paid, provisioned, usable.
- SUSPENDED: disabled by admin/risk; no new API operations.
- EXPIRED: validity ended.
- REVOKED: permanently disabled.
- PROVISIONING_FAILED: payment confirmed but account/key provisioning incomplete; retryable and visible to admins.

A payment confirmation and provisioning must be idempotent. If account/key provisioning fails after payment, preserve the paid order and retry provisioning; never charge again.

## 8. Payout destinations and manual release workflow

Merchant can register one or more payout destinations:
- PIX: key type + PIX key + CPF/CNPJ holder document + beneficiary name.
- IBAN: IBAN + beneficiary name + country/address/bank metadata as required.
- Crypto: wallet address + asset/currency + network/chain + memo/tag when required.

Treat all destination details as sensitive. Encrypt sensitive values at rest, mask in merchant UI, enforce merchant ownership and record changes in an audit log. Admin must re-confirm destination details before a manual transfer. No destination field triggers an automatic transfer.

Payout release states:
- FORECAST: estimated availability only.
- READY_FOR_BATCH: eligible after reconciliation and operational checks.
- BATCHED: assigned to a draft/approved batch.
- PAID_MANUAL: Master Admin recorded the external manual transfer and reference.
- ON_HOLD: compliance/risk/manual hold.
- REJECTED: release denied with reason.

A batch groups eligible releases by merchant and currency/destination. Each batch needs immutable item membership, totals, count, operator, approver (where dual control is enabled), scheduled window, execution timestamp, manual bank/chain reference, evidence attachment reference and audit log. Marking a batch PAID_MANUAL must atomically update every included release; never mark individual rows paid if batch totals do not reconcile. Prevent double inclusion and double settlement.

The current release forecast is not proof that provider funds are settled or available. Only use a verified XPAY/provider settlement source to mark READY_FOR_BATCH. In the first release, admin can record manual status but the system must not initiate transfers.

## 9. Security and compliance
- Tenant isolation on every merchant read/write.
- No secrets in Git, frontend bundles, logs or API responses.
- RLS enabled on exposed Supabase tables; policies must enforce merchant ownership.
- Service-role access only from backend.
- Audit admin actions, key issuance/revocation, beneficiary changes, batch creation/approval/paid status.
- Idempotency on orders, payments, webhook events, provisioning and batch actions.
- Money uses integer minor units or exact PostgreSQL numeric/decimal; never JS floating point.
- Validate webhook signature and event timestamp; reject replay/duplicates.
- Require explicit admin permission for payout batch actions; consider two-person approval for production.
- Never store card PAN/CVC or crypto private keys.

## 10. Acceptance criteria
- A+A+B order produces three separate license instances, account references and merchant API keys.
- All A instances map to Store A; B maps to Store B.
- No merchant can see or use another merchant's key/account.
- No merchant can select or override XPAY Store.
- Order cannot activate from browser redirect.
- Duplicate webhook creates no duplicate licenses or keys.
- One revoked license key does not affect another license.
- Payout destinations are encrypted/masked and merchant-scoped.
- Forecasts remain non-paid until a Master Admin batch is manually marked paid.
- Batch totals reconcile exactly and items cannot be included twice.
- No real payout API is called in this release.
