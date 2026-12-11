# Phase 1 — implementation checkpoint (2026-12-11)

## Scope
Functional development only. No visual redesign. MBWAY.PRO sells perpetual licenses and manages virtual references; XPAY owns future customer payment processing. PIX license billing stays on the existing rail until any dedicated XPAY purchase Store is confirmed. Never expose upstream credentials or claim virtual accounts hold real funds.

## Repositories / PRs
- Backend: https://github.com/mgjexpert/mbway.pro-backend/pull/5
- Frontend: https://github.com/mgjexpert/mbway.pro-frontend/pull/3
- Both branches: feat/phase1-license-engine

## Implemented in review branches
- SQL candidate: supabase/phase1/license-engine.candidate.sql (not an applied migration).
- Multi-item orders and 1–20 total units, authoritative catalog snapshot and transaction, stable checkout request ID, one reference per license unit.
- Atomic verified confirmation; exact amount/currency; duplicate confirmation is idempotent; merchant restrictions preserved.
- Key hash and tenant-scoped license FK, one active key per license, atomic rotation; authenticated owner only.
- Backend feature gate MBWAY_LICENSE_ENGINE_V2 (disabled unless explicitly true); reconciliation rate limit 30 seconds; no new end-customer payments.
- Frontend quantities, order retry and recovery in the same browser tab, per-license references and key issuance UI.
- Ambiguous membership now fails closed instead of selecting an arbitrary merchant. Merchant selection UI is still needed for users with multiple memberships.

## Test evidence
- https://github.com/mgjexpert/mbway.pro-backend/actions/runs/48889856970 — first SQL fixture suite passed.
- https://github.com/mgjexpert/mbway.pro-backend/actions/runs/48890603134 — expanded SQL fixture suite passed.
- https://github.com/mgjexpert/mbway.pro-backend/actions/runs/48890603319 — backend CI passed at ba7c465. Later membership change requires its own CI result.
- https://github.com/mgjexpert/mbway.pro-frontend/actions/runs/48890811068 — frontend CI triggered; check final status.
- Fixture database PostgreSQL 17 uses synthetic merchants and minimal dependencies of migrations 0011 and 0012; not a copy of production. No live payment or transfer was performed.

## Release gates / remaining work
1. Review and run full migration on isolated Supabase with actual schema and RLS; generate migration using Supabase CLI; reconcile applied history and verify backup. CLI is not available in current execution container. Do not apply candidate blindly to production.
2. Add handler-level mocked provider timeout/replay and webhook tests, verify payment reference semantics, run end-to-end sandbox PIX including missing/reordered webhooks and recovery. Do not send real payment without approval.
3. Validate frontend build and end-to-end against V2 staging backend, authenticated flows and tenant isolation. Frontend must not go live independently of migration and backend gate.
4. Implement independently verified IBAN/USDT license billing, admin review and evidence, payout destinations, forecasts and manual batches. No automatic payouts. Do not publish fabricated balances or settlement forecasts.
5. Confirm commercial terms and XPAY capabilities, Store ownership, provider authorization, webhook contract and settlement reconciliation. No merchant customer payment processing until verified.
6. Update production deployment only after release gates pass, with rollback plan. No production migration or feature flag change has occurred in this checkpoint.
