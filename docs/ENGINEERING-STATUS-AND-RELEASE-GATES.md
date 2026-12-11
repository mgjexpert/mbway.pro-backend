# MBWAY.PRO + XPAY — Engineering Workstream Status

Updated: 2026-12-11

## Branch
feat/mbway-license-accounts-payouts

## Confirmed source-code findings
- MBWAY backend currently has migrations 0001–0012. Migration 0011 models one order item per order (quantity must equal 1), unique order_id on platform_order_items and one license per order. It cannot represent A+A+B in one order.
- Migration 0011 confirmation RPC activates the merchant and license immediately after verified MisticPay confirmation.
- MBWAY backend billing source still calls MisticPay and uses the current single-item order flow.
- Current source contains over-escaped CPF regex patterns in checkout sanitization/validation; this is a confirmed defect in the inspected source and must be corrected as part of checkout replacement.
- MBWAY frontend dashboard exposes merchant Providers and Stripe connection form. This conflicts with the approved product boundary.
- MBWAY merchant API keys currently exist at merchant scope; they are not yet one key per license/account.
- XPAY backend has Store-scoped API keys with SHA-256 hashes, scopes and one-time issuance.
- XPAY direct payment service uses Store routing rules and currently executes Stripe only in the inspected payment service.
- XPAY finance release forecast and payout request primitives exist, but they do not yet implement the requested immutable manual payout batch workflow.
- XPAY webhook and checkout behavior require a dedicated platform integration contract and tests.

## Approved target behavior
1. MBWAY.PRO is a platform merchant/client of XPAY.
2. MBWAY.PRO holds one internal XPAY API key per tier Store, server-side only.
3. Every purchased license unit becomes one license instance and one virtual account reference.
4. Every license instance receives its own MBWAY.PRO account API key, scoped to that account. This is distinct from the XPAY Store key.
5. A+A+B creates three instances and three MBWAY account keys.
6. Product code fixes the internal Store mapping; merchant/browser cannot choose a Store.
7. MBWAY.PRO owns license billing. The currently implemented MisticPay PIX flow remains separate from merchant processing. Moving license collection to XPAY is a proposal pending confirmation of a dedicated purchase Store and contract; do not automatically use A/B/C or disable MisticPay. IBAN/USDT manual confirmation remains a requirement, not a verified implementation.
8. Merchant end-customer payment processing is not enabled in this release.
9. Merchant payout destinations support PIX, IBAN and Crypto.
10. "Liberações previstas" is a forecast. Only Master Admin can build/approve batches and record manual external transfers. No automatic payout API is called.

## Current branch contents
- docs/ARCHITECTURE-XPAY-LICENSE-ACCOUNTS.md
- docs/PAYOUTS-MANUAL-BATCHES.md
- docs/XPAY-API-AND-WEBHOOK-CONTRACT.md

## Blocking dependencies before code can be safely migrated/deployed
- Supabase access was recovered in the preceding audit: MBWAY-db, project ref petbrfswseaszfsrtzgz. The database has two auth users, two merchants, one admin, three tiers, and no orders, payments, licenses, keys or provider connections at that audit snapshot. Verify again immediately before migration; compare migration history, RLS, grants and privileged RPCs.
- XPAY production Store ownership, purchase-processing Store and the three per-Store API keys must be verified by an XPAY administrator. Raw API keys must be entered only into deployment secrets.
- XPAY webhook signing format, event delivery/retry behavior and authoritative session status must be verified against the live implementation.
- The exact provider payout settlement data contract must be verified before displaying funds as eligible for manual release.

## Required implementation sequence
A. Recheck the correct MBWAY.PRO Supabase project and reconcile actual schema/migration history.
B. Implement schema migration: multi-item orders, quantity expansion, license instances, virtual account references, account API key hashes, webhook inbox, payout destinations, payout forecasts and manual batch tables.
C. Implement atomic multi-item license billing and idempotent provisioning with the existing verified payment method; implement XPAY purchase adapter only after the designated billing Store and payment contract are confirmed.
D. Implement per-license account API key issuance/rotation/revocation and keep XPAY Store keys server-side.
E. Implement payout destination APIs, forecast read model and Master Admin batch workflow with immutable snapshots and manual execution evidence.
F. Update frontend: remove merchant provider setup; add multi-license purchase, My Accounts, account key reveal-once, developer docs, destinations and expected releases; add Master Admin payout batches.
G. Add unit/integration/security tests; run build/typecheck; deploy to staging; verify test purchase and batch dry-run.
H. Deploy production only after all release gates pass.

## Production safety
This branch now includes runtime boundary guards and regression tests (commits 64a7654 and aaea495). Tests have been authored, not executed. Provider setup, merchant-scoped key issuance and new end-customer payments are deliberately blocked until their replacements are ready. Historical webhook and read/revocation routes remain in place. CPF fix is separate PR #4. No changes in these branches have been deployed. No live payment, payout, database migration, Store mutation or credential creation has been performed.

## Canonical release checkpoint — 2026-12-11
- Repositories: mgjexpert/mbway.pro-backend, mgjexpert/mbway.pro-frontend, mgjexpert/xpay-backend, mgjexpert/xpay-frontend, mgjexpert/xpay-checkout (all main package manifests retrieved on 2026-12-11).
- Related draft PRs: backend #3 (this branch), backend #4 (CPF), frontend #2, XPAY backend #1. All reported open and mergeable before this branch's new commits.
- Decision: one virtual account per purchased unit; A+A+B produces three accounts; keys must be license-scoped, never merchant-wide. No plaintext keys in database; generate on authenticated owner claim/rotation, not in an unattended webhook. Never expose XPAY credentials or internal Store mapping in merchant-facing payloads.
- P0: build/test guards and CPF fix; align frontend with licenses-only boundary; implement multi-item DB + transactional order/payment confirmation, verified PIX and manual billing; add account-scoped key issuance and tenant isolation.
- P1: complete admin payout destinations/forecasts/manual batches with immutable snapshots and evidence; keep forecasts distinct from real funds. Validate XPAY contracts, provider authorization, limits and settlement before enabling processing.
- Release evidence required: passing CI, staging tests (A+A+B, duplicate/reordered events, wrong amount/currency, foreign tenant, revoked key), migration review and backup, authenticated status checks, no secret exposure, production smoke tests. No real payment/payout test without explicit authorization.
- Vercel prior reported image optimization quota exhaustion is distinct from project suspension; investigate static logo assets/unoptimized images before moving hosts. Current hosting health not verified.
