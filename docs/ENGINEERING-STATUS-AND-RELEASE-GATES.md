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
7. License purchase is processed by XPAY and confirmed by authenticated webhook/server-side status.
8. Merchant end-customer payment processing is not enabled in this release.
9. Merchant payout destinations support PIX, IBAN and Crypto.
10. "Liberações previstas" is a forecast. Only Master Admin can build/approve batches and record manual external transfers. No automatic payout API is called.

## Current branch contents
- docs/ARCHITECTURE-XPAY-LICENSE-ACCOUNTS.md
- docs/PAYOUTS-MANUAL-BATCHES.md
- docs/XPAY-API-AND-WEBHOOK-CONTRACT.md

## Blocking dependencies before code can be safely migrated/deployed
- The Supabase connector available to this session does not list the MBWAY.PRO project. The known project reference in prior project context is petbrfswseaszfsrtzgz, but the connected Supabase account currently exposes only unrelated projects. Do not apply a migration to another project.
- XPAY production Store ownership, purchase-processing Store and the three per-Store API keys must be verified by an XPAY administrator. Raw API keys must be entered only into deployment secrets.
- XPAY webhook signing format, event delivery/retry behavior and authoritative session status must be verified against the live implementation.
- The exact provider payout settlement data contract must be verified before displaying funds as eligible for manual release.

## Required implementation sequence
A. Connect the correct MBWAY.PRO Supabase project; inspect actual schema and migration history.
B. Implement schema migration: multi-item orders, quantity expansion, license instances, virtual account references, account API key hashes, webhook inbox, payout destinations, payout forecasts and manual batch tables.
C. Implement MBWAY backend XPAY adapter, purchase checkout/session creation, webhook verification, status reconciliation and idempotent provisioning.
D. Implement per-license account API key issuance/rotation/revocation and keep XPAY Store keys server-side.
E. Implement payout destination APIs, forecast read model and Master Admin batch workflow with immutable snapshots and manual execution evidence.
F. Update frontend: remove merchant provider setup; add multi-license purchase, My Accounts, account key reveal-once, developer docs, destinations and expected releases; add Master Admin payout batches.
G. Add unit/integration/security tests; run build/typecheck; deploy to staging; verify test purchase and batch dry-run.
H. Deploy production only after all release gates pass.

## Production safety
No code changes in this documentation-only branch have been deployed. No live payment, payout, database migration, Store mutation or credential creation has been performed.
