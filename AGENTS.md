# AGENTS.md — MBWAY.PRO Backend

You are implementing a production-grade multi-provider payment orchestration platform. Read README.md, docs/PRODUCT-AND-ARCHITECTURE.md, docs/API-CONTRACT.md and all Supabase migrations before changing code.

## Execution rules

1. Inspect the repository and existing Supabase project before implementing. Do not assume an empty remote database; generate migrations and report drift.
2. Work in small vertical slices. Add tests with each feature. Never claim live payments work until provider credentials, webhooks, reconciliation and end-to-end tests prove it.
3. Use TypeScript strict mode, schema validation at every API boundary, structured logs and correlation IDs.
4. Use integer minor units or PostgreSQL numeric for money. Never use JS floating point for financial arithmetic; use a decimal library.
5. Every merchant query must be tenant-scoped server-side. Never trust merchant_id supplied by a browser without checking membership.
6. Provider credentials and webhook secrets are encrypted at rest, never logged, never returned by APIs, never included in error traces.
7. Merchant DTOs must not contain provider type, provider account label, provider account ID, internal route, routing decision, upstream transaction ID or upstream fee.
8. All merchant-facing charges show one MBWAY.PRO fee only. Upstream provider costs are internal accounting data.
9. Use idempotency for reservation and merchant payment creation. Persist an attempt before making upstream calls.
10. A timeout with unknown outcome is not a decline. Reconcile the original attempt before any fallback.
11. Webhooks are untrusted input. Verify signatures where supported; deduplicate; persist; enqueue; respond quickly; verify transaction state server-to-server where signatures are absent or insufficient.
12. Do not store card PAN/CVC. Use provider-hosted or tokenized payment components.
13. Never activate a merchant solely from a frontend redirect. Require confirmed reservation status and admin approval.
14. MisticPay public docs reviewed for this project describe PIX in BRL and no sandbox. Keep this adapter isolated from merchant transaction routing; no automated live test calls.
15. No secrets in Git. Provide .env.example with names only.

## Required implementation sequence

A. Project foundation, health endpoint, config validation, logging, error model, test harness.
B. Supabase migrations, Auth integration, RBAC, merchant isolation.
C. Provider adapter contract and Stripe connection management.
D. Provider Manager admin endpoints: create, validate, connect, balance/capabilities refresh, webhook auto-setup where API permissions support it, disable, rotate credentials.
E. Routing policy resolver: override precedence, eligibility, single/threshold/weighted/manual, immutable decision snapshot.
F. Reservation and FX service; MisticPay adapter with webhook inbox and server-side status confirmation.
G. Merchant payment API and Stripe adapter, idempotency, retries, safe fallback rules.
H. Ledger, reconciliation, refunds/disputes and settlements.
I. Merchant/admin APIs, audit logs and integration tests.
J. Security review and staged deployment.

## Tests required

- Cross-merchant access denied.
- Non-admin cannot read provider connection metadata.
- Merchant API responses never include provider identifiers or provider errors.
- Secret key never appears in logs, response JSON or database plaintext.
- Duplicate payment request creates one payment.
- Duplicate webhook changes ledger once.
- Timeout/unknown outcome does not route a second charge.
- Override beats merchant rule, tier rule and global rule.
- Ineligible route is skipped before provider request.
- Demo merchant cannot create real payment or production API key.
- Reservation is not paid by redirect alone.
- Ledger entries balance per currency and are append-only.
