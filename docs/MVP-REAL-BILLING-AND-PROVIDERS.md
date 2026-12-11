# MBWAY.PRO MVP Real — Billing and provider operations

## Production API configuration

Set these variables on the **mbway-pro-api** Vercel project (server-side only):

| Variable | Required | Purpose |
|---|---:|---|
| `SUPABASE_SERVICE_ROLE_KEY` | Yes | Trusted backend database operations; use the legacy service_role key from Supabase API settings |
| `MISTIC_PAY_CLIENT_ID` | Yes for platform checkout | MisticPay access key Client ID (`pk_...`) |
| `MISTIC_PAY_CLIENT_SECRET` | Yes for platform checkout | MisticPay access key Client Secret (`sk_...`) |
| `MISTIC_PAY_API_BASE` | No | Defaults to `https://api.misticpay.com/api` |
| `MBWAY_PUBLIC_API_URL` | No | Defaults to `https://api.mbway.pro`; used in per-payment webhook URLs |
| `MBWAY_CREDENTIALS_ENCRYPTION_KEY` | Yes for Stripe provider storage | 32-byte key encoded as 64 hex characters |
| `SUPABASE_URL` | Yes | Supabase project URL |
| `SUPABASE_PUBLISHABLE_KEY` | Yes | Existing publishable key |

Generate the encryption key locally with Node.js:

```powershell
node -e "console.log(require('crypto').randomBytes(32).toString('hex'))"
```

Never put secrets in the frontend project, source code, GitHub, browser storage, or a normal plaintext database column. Set secret variables as **Sensitive/Encrypted** and target Production (and Preview only if a separate test environment is intended). Redeploy after changing environment variables.

MisticPay uses HTTP Basic derived from `Client_ID:Client_Secret`. There is no MisticPay webhook signing secret in this integration. Instead, every checkout receives a unique high-entropy callback token; the webhook then triggers an authenticated transaction lookup at MisticPay before any license activation.

## Platform access purchase

### `POST /api/billing/checkout`

Bearer-authenticated; requires verified email. Body:

```json
{
  "tier_code": "D0_UNLIMITED",
  "payer_name": "Buyer Name",
  "payer_document": "12345678909"
}
```

The API reads price from the server-side catalog, obtains a live EUR/BRL quote, freezes the quote and order snapshot, creates a PIX charge, and returns QR/copy-paste data.

### `GET /api/billing/orders`

Returns the authenticated buyer's orders.

### `GET /api/billing/orders/{orderId}`

Returns the buyer's order, items and current payment state/PIX details.

### `GET /api/licenses/me`

Returns permanent licenses owned by the authenticated buyer.

### `POST /api/webhooks/misticpay?token={per-payment-token}`

MisticPay callback. A callback alone never activates an account. The API calls `POST /api/transactions/check`, verifies `COMPLETO`, `DEPOSITO`, BRL amount and currency, then calls the transactional database function. The database function atomically confirms payment, creates one perpetual license, activates the merchant and enables the processing entitlement.

## Merchant provider connection (Stripe)

A merchant owner/admin configures their own Stripe account. This is not the platform's MisticPay credential.

### `POST /api/providers/stripe/connect`

Bearer-authenticated. Body:

```json
{
  "secret_key": "sk_test_...",
  "publishable_key": "pk_test_...",
  "webhook_secret": "whsec_..."
}
```

The API validates the key with Stripe, encrypts the secret and webhook signing secret using AES-256-GCM, and stores ciphertext in `provider_connections`. The plaintext secret is never returned. The webhook endpoint to register in Stripe is:

`https://api.mbway.pro/api/webhooks/stripe`

Subscribe to at least `payment_intent.succeeded`, `payment_intent.payment_failed`, and `payment_intent.canceled`. Configure the resulting `whsec_...` in the connection request.

### `GET /api/providers`

Returns connection metadata only; no credentials.

### `POST /api/payments`

Bearer-authenticated. Requires the merchant to have an active perpetual license and `processing_enabled=true`, plus an active Stripe connection. Body:

```json
{
  "amount": 25.00,
  "currency": "BRL",
  "idempotency_key": "merchant-order-000001",
  "merchant_reference": "order-000001",
  "customer": { "email": "customer@example.com" },
  "metadata": {}
}
```

The MVP router uses the merchant's single connected Stripe account (SINGLE strategy). It records the payment, routing decision and provider attempt. Stripe webhooks update the payment state. Additional providers and weighted/threshold routing remain subsequent increments.

## Merchant API keys

### `GET /api/merchant/api-keys`
Lists the authenticated merchant's API key metadata only.

### `POST /api/merchant/api-keys`
Issues a key after the merchant has an active perpetual license. Body:

```json
{ "label": "Production checkout" }
```

The plaintext key (`mbp_live_...`) is returned once. The database stores only SHA-256 hash, prefix, status and usage metadata. Send it on merchant payment requests using `x-mbway-api-key`. Keys are merchant-scoped and can be revoked with `DELETE /api/merchant/api-keys/{id}`.

### Merchant payment API

`POST /api/payments` accepts either a verified dashboard Bearer session or an issued `x-mbway-api-key`. The request must include an `idempotency_key` in the JSON body. The API verifies merchant activation and provider connection before routing.

## Important MVP constraints

- License purchase PIX (MisticPay) and merchant payment processing (Stripe) are separate flows and ledgers.
- Automatic license activation also enables merchant processing in the platform state; it does not manufacture a provider connection.
- A merchant without an active provider connection can access the dashboard and configure one, but cannot create a live payment.
- Stripe test mode is recommended for initial verification. Do not send live payments until the full flow and webhook have been verified.
- FX uses the public open.er-api.com EUR rates endpoint and stores the quote timestamp/rate. Confirm commercial FX margin and quote validity before broad launch.
