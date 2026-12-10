# MBWAY.PRO — Product & Technical Architecture

Status: implementation baseline, 9 December 2026
Owner: MBWAY.PRO product / engineering

## 1. Product boundary

MBWAY.PRO is the merchant-facing provider and commercial relationship. The merchant must never learn or infer which underlying provider, account label, route, upstream fee or routing policy processed a payment.

Internal provider data is restricted to authorised MBWAY.PRO operations staff. Merchant API responses, dashboards, exports, receipts, notifications and support-facing views use MBWAY.PRO terminology and stable MBWAY.PRO transaction identifiers.

The merchant sees one consolidated MBWAY.PRO fee. Never show a separate provider-fee line. Internal cost accounting may store provider costs, but those are platform-only fields.

## 2. Runtime architecture

- Frontend: Next.js App Router on Vercel.
- Backend: TypeScript API, initially Vercel Node.js functions/route handlers.
- Database: existing Supabase PostgreSQL project.
- Authentication: Supabase Auth; backend checks membership, role, merchant scope and account state on every request.
- Email: Resend on the mbway.pro domain.
- DNS / edge: Cloudflare.
- Optional workers: AWS EC2 only when durable queues, scheduled reconciliation or long-running jobs justify a dedicated worker.
- Providers: adapter architecture. Stripe is first; XPAY and other PSPs are added as independent adapters.
- Reservation billing: separate MisticPay adapter, not part of merchant payment routing.

Do not put secrets in source control. DATABASE_URL, DIRECT_URL, Supabase service-role credentials, Resend API key, MisticPay credentials, Stripe keys and encryption keys are deployment secrets.

## 3. Provider Manager — deliberately simple admin UX

Admin form:

- Provider: dropdown of implemented adapters (initially Stripe).
- Account name: free text (e.g. "Conta A").
- Comments: internal notes only.
- API Key / Secret Key: password input, secret, never returned after save.
- Publishable Key (PK): optional where supported; public credential but internal configuration.
- Button: "Validate & connect".

On submit, backend:
1. Validates the selected adapter and credential format.
2. Calls the provider's account identity endpoint and verifies credentials.
3. Reads account ID, legal display name, country, default currency, available balance and pending balance where supported.
4. Discovers enabled payment methods/capabilities and currencies where the provider API exposes them.
5. Attempts automatic webhook endpoint creation/configuration using the provider API, if supported by that provider and key permissions.
6. Stores webhook endpoint ID and signing secret encrypted. If the provider cannot create webhooks by API, return precise manual setup instructions and keep connection in "Webhook setup required" state.
7. Performs a signed test/health check and records last successful check.
8. Stores the secret using envelope encryption (KMS or application encryption key); never logs or returns it.
9. Displays status, account name, provider (admin only), internal account identifier, balance snapshot, available methods and last sync.

The admin must not need to know provider endpoint paths or manually configure webhooks when the provider API supports it. Never claim auto-configuration succeeded unless the provider confirms it.

For Stripe, API key permissions and account ownership matter. A standalone account's secret key can only manage that account. Creating a webhook endpoint requires the relevant API permissions. If the key cannot create one, show the exact action required in the Stripe dashboard and allow an admin to enter the webhook signing secret securely.

The Publishable Key is not the server authentication credential. Server-side payment creation uses the Secret Key. The PK is only used by approved client-side Stripe.js flows where applicable.

## 4. Provider connection lifecycle

States:
- DRAFT
- VALIDATING
- CONNECTED
- WEBHOOK_SETUP_REQUIRED
- DEGRADED
- DISABLED
- REVOKED

Connection health is separate from route eligibility. A connected account may still be ineligible for a given currency, payment method, merchant, country, tier or transaction type.

Provider account internal fields:
- id, provider_type, account_label, internal_notes
- provider_account_id, legal_entity_reference (internal)
- encrypted_secret, encryption_key_version, publishable_key
- country, default_currency, supported_currencies
- capabilities/payment_methods
- webhook_endpoint_id, encrypted_webhook_secret
- connection_status, health_checked_at, balance_synced_at
- created_by, updated_by, timestamps

Never expose account_label or provider_type through merchant-facing DTOs.

## 5. Routing engine

The engine chooses a route before a payment attempt is created. Supported strategies:
- SINGLE: one selected eligible account.
- THRESHOLD: use priority account until a configured amount/volume threshold, then next account.
- WEIGHTED: allocate separate new transactions by configured percentages.
- MANUAL: administrator-selected account.

Precedence:
1. merchant + currency + optional method override
2. merchant-level override
3. tier + currency + optional method rule
4. global currency/method rule
5. no route => reject safely before contacting a provider

Eligibility filters:
- connection status and health
- currency and method capability
- merchant/tier allowlist
- country / legal-entity constraints
- configured amount and volume limits
- provider-specific risk or compliance state
- operational circuit breaker

Each decision stores an immutable snapshot: internal provider connection ID, policy ID/version, strategy, currency, method, reason code, decision timestamp and eligibility checks. These fields are internal-only.

A weighted policy distributes across different payment transactions; it does not split one card/PIX payment across accounts.

Fallback safety: if an upstream request times out and the outcome is unknown, do not send the payment to another account. Query/reconcile the original attempt first. A fallback is permitted only after the original attempt is conclusively known not to have created a charge.

## 6. Merchant experience and demo lifecycle

Lifecycle:
1. Visitor registers.
2. Merchant profile is created in PENDING_ONBOARDING.
3. Merchant gets DEMO access immediately after email verification.
4. Demo dashboard uses seeded/synthetic data with visible "DEMO" labels.
5. Merchant can complete business profile and select tier / quantity.
6. Reservation checkout is priced in EUR; an FX quote converts the amount to the payment currency required by the reservation provider.
7. Merchant is not activated by browser redirect. Backend waits for a verified provider webhook and/or server-side transaction status confirmation.
8. After confirmed reservation payment, status becomes PAID_PENDING_REVIEW.
9. Compliance / operational review and route availability checks are completed.
10. Admin activates merchant. Only then can production API keys, live routes and real payment creation be enabled.

Suggested states:
- DEMO
- PENDING_ONBOARDING
- RESERVATION_PENDING
- RESERVATION_PAID
- PAID_PENDING_REVIEW
- ACTIVE
- SUSPENDED
- REJECTED

A successful reservation payment is not, by itself, a guarantee of payment processing approval or 10–15 minute activation.

## 7. Reservation checkout — MisticPay adapter

The public documentation reviewed at https://docs.misticpay.com/ describes PIX cash-in, BRL amounts, payer name and CPF/CNPJ document, Basic authentication using an access-key pair, transaction lookup, balance and webhooks. It explicitly says there is no sandbox. Confirm the merchant's actual MisticPay account/API entitlement before implementation.

Important constraints:
- MisticPay API amount is BRL, not EUR.
- Checkout catalog and reservation prices remain denominated in EUR.
- At checkout, obtain a fresh FX quote from a configurable FX adapter, convert EUR to BRL, apply the agreed rounding rule, store source/rate/timestamp/expiry and show the customer the exact PIX amount due in BRL before creating the charge.
- Never silently charge a stale quote. Quote expiry requires a fresh quote and renewed customer confirmation.
- The documented PIX create request requires payerName, payerDocument, amount and description. Collect CPF/CNPJ only if required for this payment flow and handle it as sensitive personal data.
- Generate an internal reservation ID first and send it as transactionId. Use it for idempotency and reconciliation.
- The webhook is a notification, not unquestionable proof. Deduplicate events and confirm final status through the provider's transaction-check endpoint before marking paid.
- Public docs do not establish a test sandbox or a EUR-denominated charge. Use a controlled, low-value production verification only after explicit approval; do not run live tests automatically.

Do not conflate MisticPay reservation collection with the merchant's later payment-processing provider.

## 8. FX service

Implement an interface, not a hard-coded public API:
- getQuote(baseCurrency, quoteCurrency, amount)
- quote provider name and source timestamp
- rate, converted amount, rounding mode
- quote expiry and cache policy
- failure policy (fail closed; do not invent a rate)

The EUR reservation amount is the commercial source amount. BRL is the provider settlement/charge amount for PIX. Store both amounts and the exact rate used. Display any FX conversion and final payable amount before confirmation. The exchange-rate source must be selected and approved before live checkout.

## 9. Financial model and merchant transparency

Merchant-facing dashboard:
- gross received
- MBWAY.PRO fee (one consolidated commercial fee)
- refunds / reversals
- net merchant amount
- pending / in transit
- available (only when confirmed by the underlying authorised funds-flow model)
- payouts and settlement history

Never show "Provider Fee", Stripe, XPAY, MisticPay, provider account labels or routing. Internal finance can separately store upstream costs and margin. Do not represent a platform ledger balance as safeguarded client funds or a regulated wallet unless the legal model and safeguarding arrangements support that representation.

The previously discussed 12% MBWAY.PRO fee must be configured as a commercial pricing rule and confirmed in merchant terms. Do not hard-code it into payment calculations.

## 10. AI onboarding assistant (optional, post-core)

Add a webchat assistant through a backend-controlled AI gateway. It may:
- explain plans and required information
- collect onboarding answers
- guide a merchant through demo and reservation checkout
- summarise incomplete onboarding and hand off to human support

It must not:
- access provider credentials or internal account labels
- reveal provider identities, routing or upstream fees
- approve compliance, activate a merchant or create production keys autonomously
- modify financial balances or routing rules
- claim payment is complete without backend-confirmed status

Tool access must be allowlisted, tenant-scoped, logged and rate-limited. Human approval is required for activation and financial/admin actions.

## 11. Operational controls

- Signed webhooks where supported; otherwise verify event via provider API before state change.
- Webhook inbox with deduplication and retry-safe processing.
- Idempotency key for every payment creation.
- Append-only financial ledger; corrections use compensating entries.
- Reconciliation job compares internal attempts/ledger to provider transactions and balances.
- Circuit breaker and manual disable for each connection.
- Admin audit log for all connection, routing, tier, fee and activation changes.
- MFA and role-based admin permissions.
- Merchant isolation enforced in database and API, not merely frontend filters.
- No card data stored by MBWAY.PRO; use provider-hosted/tokenized payment UI.
- Generic merchant-facing errors; detailed provider error mapping remains internal.

## 12. Deployment recommendation

Start with Vercel API + Supabase PostgreSQL. Use Vercel Cron or a durable queue for scheduled work only where execution limits and retry semantics are sufficient. Add an AWS EC2 worker for long-running/reliable background processing when needed. Keep one codebase and separate API/worker entrypoints so deployment topology can evolve without changing business logic.

Required environment variables are documented by name only in .env.example. Never commit actual values.


## 12. Reservation payment methods and manual settlement confirmation

PIX through MisticPay is the initial automated reservation method and is BRL-only. EUR remains the catalogue currency; a fresh server-side FX quote is required and the merchant confirms the final BRL amount before charge creation.

Crypto and IBAN are request-only methods initiated through WebChat. The team provides payment instructions, the merchant uploads a proof, and a manual review case is created. A proof is evidence for review, not proof that funds have arrived. Only an authorised human operator may confirm actual receipt, record received amount/currency/reference and mark the reservation paid. The onboarding estimate is approximately 30 minutes after the team confirms receipt of funds; it is not a guaranteed SLA. PIX confirmation may be immediate when MisticPay confirms the transaction, but production merchant activation remains subject to outstanding compliance and operational checks.

## 13. Promotional pricing

Initial launch campaign:
- D0 Unlimited: base €500, promotion €400 (20% discount).
- D0 Limited: base €200, promotion €180 (10% discount).
- D3 Unlimited: €60, unchanged.

Campaigns are data-driven and configurable. Store base price, promotional price, discount, campaign reference and final reservation price snapshot. Historical reservations must never change when campaign prices are edited or expired. Reservation discounts do not modify tier limits, settlement terms or the separately configured 12% commercial transaction fee.

## 14. OpenBot operations and customer channels

A dedicated OpenBot team supports MBWAY.PRO operations through a shared conversation/task layer:
- Operations Orchestrator
- Onboarding & Customer Success
- Payments Operations
- Customer Support
- Digital Business Consultant
- Social Media & Content
- Human Operations Lead for approvals

WebChat, Telegram and WhatsApp are channel adapters into one customer operations layer. Identity linking must be verified; Telegram usernames or WhatsApp phone possession alone must not grant access to sensitive merchant data. Use official WhatsApp Business APIs or an approved BSP, with opt-in, template and messaging-window compliance.

Agents may explain, collect, classify, prepare, draft and escalate. Human approval remains mandatory for manual funds confirmation, compliance, activation, production keys, routing changes, refunds, ledger changes, custom commercial commitments and external publication. Agents use scoped backend tools; they do not access the database or provider secrets directly.

## 15. Digital Business Services

A configurable service catalogue may include Campaign Analysis, Lead Research, Creative Prompt Packs, Sales Page/Landing Page development and Growth Consultation. Each order needs an approved scope, price model, fulfilment owner, deliverables, due date and acceptance workflow.

Social Media Management panel services and temporary numbers are future offerings and remain disabled until supplier due diligence, legal/privacy/platform-policy and anti-abuse reviews are complete. Temporary numbers must not be offered for bypassing identity verification or platform safeguards.

Implementation detail and role permissions: `docs/OPENBOT-OPERATING-TEAM-AND-SERVICES.md`.
Delivery order and release gates: `docs/DELIVERY-ROADMAP.md`.
