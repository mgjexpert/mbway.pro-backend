# MBWAY.PRO Backend

The backend is the single authority for merchant access, provider connections, routing, payment orchestration, reservation billing, webhooks and the financial ledger.

## Product boundary

Merchants contract with and integrate **MBWAY.PRO**. Provider identities, provider account labels, routing decisions, upstream fees and provider credentials are internal operational data and must never be exposed through merchant-facing APIs, logs, exports, emails or UI.

## Initial architecture

- TypeScript / Node.js API (Next.js route handlers or a dedicated Node service).
- Supabase PostgreSQL as the system of record.
- Supabase Auth for identity; backend-enforced RBAC and tenant isolation.
- Provider adapters: Stripe first; XPAY and other providers later.
- Separate reservation billing adapter: MisticPay (PIX / BRL according to currently reviewed public docs).
- Durable webhook inbox, idempotent processing, reconciliation and append-only ledger.
- Vercel deployment initially; AWS EC2 worker/service can be added when durable jobs or operational needs justify it.

## Read first

- [Product and architecture](docs/PRODUCT-AND-ARCHITECTURE.md)
- [API contract](docs/API-CONTRACT.md)
- [Database migration](supabase/migrations/0001_initial.sql)

## Security rules

- Never commit credentials, service-role keys, database URLs, webhook secrets or customer PII.
- Store provider secret keys encrypted server-side; never return them after creation.
- Publishable keys are not secret, but still remain internal configuration unless a client-side integration explicitly needs them.
- Provider identity and routing metadata are internal-only.
- Never retry a payment on another provider if the first provider's outcome is unknown.
- No live payment activation until provider, entity, funds-flow and regulatory approvals are confirmed.

## Environments

Use separate credentials and provider connections for development, test and live. Do not use the MisticPay live API for automated tests: its public documentation currently states that it has no sandbox.
