# MBWAY.PRO — Delivery Roadmap & Definition of Done

Status: implementation plan — 9 December 2026

## Product workstreams

### P0 — Platform foundation
- Next.js App Router + TypeScript frontend.
- Supabase Auth and PostgreSQL.
- Merchant, membership, admin RBAC and tenant isolation.
- Server-only secrets, encryption service, audit log.
- CI checks, preview deployments, environment separation and error monitoring.

Exit criteria: registration/login works; merchant data is isolated; admin access is protected; no secret appears in browser bundles or logs.

### P1 — Merchant experience
- Public landing, pricing, registration, email verification and demo dashboard.
- Merchant profile and progressive onboarding.
- Tier and quantity selection.
- Promotional campaign pricing: D0 Unlimited €400 (20% off €500), D0 Limited €180 (10% off €200), D3 Unlimited €60 unchanged.
- Promotion engine stores base price, promotional price, campaign, active window and status. No hard-coded discount in payment logic.
- Reservation snapshots original price, discount, final EUR amount and campaign reference so later price changes do not rewrite historic reservations.

Exit criteria: user can register, verify email, access isolated DEMO, choose plan/quantity and see an auditable quote.

### P2 — Reservation collection
- PIX BRL through MisticPay adapter only after credentials and live account are explicitly configured.
- EUR catalogue → server-side FX quote → BRL PIX amount.
- Store FX source, rate, quote timestamp, expiry and rounded amount.
- Require customer confirmation of final BRL amount.
- Webhook inbox, signature/verification strategy, provider status lookup, idempotency and reconciliation.
- Crypto and IBAN shown as “Request instructions via WebChat”; manual payment case with proof upload, expected amount/currency, reference, operator review and evidence.
- Proof upload never marks payment paid.
- Human operator confirms funds actually received, then marks manual reservation paid with evidence and audit reason.
- Estimated onboarding: approximately 30 minutes after receipt of funds has been confirmed by the team; not a guaranteed SLA.
- PIX activation is immediate only for payment confirmation; merchant production activation still requires any outstanding compliance and operational checks.

Exit criteria: no browser-only payment confirmation; duplicate webhooks are safe; unknown outcomes reconcile; manual proof cannot bypass operator review.

### P3 — Merchant payments and provider routing
- Provider connection manager: Stripe first; simple provider/account label/comments/secret/PK form.
- Validate identity, capabilities, currencies, balance and webhook setup where permissions allow.
- Encrypted secrets, rotate/revoke, no secret reveal.
- Routing policies and merchant/currency/method overrides.
- Merchant-safe API responses and consolidated MBWAY.PRO fee.
- Idempotent payment creation, attempt tracking, safe fallback and reconciliation.
- Production keys only for ACTIVE merchants.

Exit criteria: test matrix covers success, failure, timeout/unknown, duplicate webhook, refunds, disabled account and no eligible route.

### P4 — Operations console and OpenBot team
- Merchant onboarding queue and status.
- Manual Crypto/IBAN payment review queue.
- Customer support inbox with shared WebChat/Telegram/WhatsApp conversation model.
- Agent task queue, role permissions, audit and human takeover.
- OpenBot agents: Operations Orchestrator, Onboarding & Customer Success, Payments Operations, Customer Support, Digital Business Consultant, Social Media & Content.
- Human approval gates for payment confirmation, compliance, activation, routing, refunds and publication.

Exit criteria: agents can read and prepare tasks but cannot independently approve restricted operations; all channel conversations resolve to verified customer identity where account data is requested.

### P5 — Digital Business Services
- Configurable service catalogue and order lifecycle.
- Campaign analysis, lead research, creative prompt packs, landing/sales pages and growth consultation.
- Service quoting, payment, assignment, deliverables and review.
- Human approval for custom scopes, pricing and external actions.

Exit criteria: each service has approved scope, price model, fulfilment owner, terms and acceptance criteria.

### P6 — Growth channels and future products
- Social media content calendar and draft approval workflow.
- Social publishing only through approved official APIs and account-level consent.
- SMM panel services only after supplier, platform policy, fulfilment and refund review.
- Temporary numbers disabled until legal, telecom, privacy and anti-abuse assessment passes.
- Do not build or market tools that facilitate bypassing identity verification, platform security or abuse controls.

## Commercial configuration

Initial reservation base prices:
- D0 Unlimited: €500.
- D0 Limited: €200.
- D3 Unlimited: €60.

Initial promotion:
- D0 Unlimited: 20% discount → €400.
- D0 Limited: 10% discount → €180.
- D3 Unlimited: no discount → €60.

These are reservation/onboarding prices, not changes to plan limits or settlement terms. The 12% commercial transaction fee remains a separately configurable contract/pricing rule and must not be conflated with the reservation discount.

## Infrastructure and deployment

- Frontend: Vercel.
- Database/Auth: existing Supabase project.
- Email: Resend on mbway.pro domain.
- DNS/edge: Cloudflare.
- MisticPay and Stripe credentials only in server-side deployment secrets.
- AWS EC2 is optional for durable workers/reconciliation when serverless execution limits justify it.
- Never apply migrations to production or run live financial tests without explicit environment and operator approval.

## Immediate engineering sequence

1. Review current repository baseline and complete architecture decisions.
2. Add schema migration for promotion snapshots, manual payment review, conversations/tasks and service catalogue/orders.
3. Build auth, merchant profile and demo dashboard.
4. Build pricing/checkout UI and reservation API.
5. Build PIX adapter and manual payment review workflow.
6. Build admin operations console.
7. Add provider manager and routing engine.
8. Add OpenBot tool contracts and agent permissions.
9. Add Telegram and WhatsApp integrations.
10. Add digital service catalogue and social workflow.

## Release gates

No production release until:
- RLS and server authorization have been independently tested.
- secrets are encrypted and excluded from logs/client.
- payment creation and webhooks are idempotent.
- reconciliation handles unknown outcomes.
- merchant DTOs contain no provider identifiers or upstream errors.
- manual proof cannot mark payment paid without human confirmation.
- AI agent tools enforce role, tenant, approval and audit controls.
- terms, pricing, refund policy, privacy notices and regulatory obligations have been reviewed.
