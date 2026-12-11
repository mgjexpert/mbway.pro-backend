# Payout Destinations, Forecasts and Manual Batches

Status: product and engineering specification. This release records instructions and manual operational status; it does not initiate a payout.

## Merchant experience
Provide a "Destino de fundos" area with add/edit/disable flows.

### PIX
Required: PIX key type (CPF, CNPJ, email, phone, random key), key value, beneficiary name, beneficiary CPF/CNPJ. Validate format by key type; do not assume key value equals holder document.

### IBAN / SEPA
Required: beneficiary name and IBAN. Optional/conditional: country, bank name, BIC/SWIFT, address, currency. Validate IBAN checksum and country length. EUR-only is a commercial rule to be confirmed, not inferred.

### Crypto
Required: asset/currency, wallet address and network/chain. Optional: memo/tag and destination label. Validate address format only where reliable for the selected network; do not infer network from address. Display a strong warning that network mismatch can cause irreversible loss.

### Security
- Encrypt full beneficiary details at rest using managed encryption keys.
- Merchant sees masked details and last four/short suffix only.
- No payout destination is returned to other merchants.
- Every create/update/disable action is audited.
- Changes to destination after batch creation must not silently alter that batch: snapshot the beneficiary details (encrypted) into the batch item at batch lock time.
- Require admin verification/hold for first destination and material changes.
- Never send a payout automatically from a destination update.

## Forecasts
Merchant area: "Liberações previstas".
Display gross, fees, net, currency, estimated release date, status, source transaction references and explanatory note. A forecast is not a promise of funds availability. Only use reconciled XPAY/provider settlement data for eligibility.

Statuses:
- PREVISTA: forecast only.
- EM_CONCILIACAO: awaiting reconciliation/provider finality.
- DISPONIVEL_PARA_BATCH: verified and eligible for admin batch.
- EM_BATCH: assigned to a batch.
- LIBERADA_MANUALMENTE: Master Admin recorded the manual transfer.
- EM_ANALISE: compliance/risk hold.
- CANCELADA: reversed/invalidated with reason.

## Master Admin workflow
1. Select release window/cut-off.
2. Load eligible release rows; exclude pending, disputed, reversed, held and already-batched items.
3. Group by merchant, currency and destination; do not combine currencies or different beneficiaries.
4. Preview gross, fees, net, item count and destination snapshot.
5. Validate available provider balance/settlement report externally.
6. Create batch in DRAFT with immutable item membership.
7. Approve batch (prefer two-person approval for live operations).
8. Operator performs the transfer manually outside MBWAY.PRO.
9. Operator records transfer reference, execution timestamp, amount, currency and evidence.
10. Master Admin marks batch EXECUTED_MANUAL; transaction updates batch and every release item atomically.
11. Notify merchant and retain immutable audit history.

A batch cannot be marked paid unless the recorded transfer amount and currency equal the batch total, every item is still eligible, and no item is included in another paid/active batch.

## Batch statuses
DRAFT → APPROVED → EXECUTED_MANUAL
DRAFT/APPROVED → CANCELLED
Any state may be placed ON_HOLD by an authorized admin with a reason. EXECUTED_MANUAL is terminal; corrections require a compensating adjustment/audit event, never destructive edits.

## Data model proposal
- payout_destinations: id, merchant_id, type, label, encrypted_payload, masked_summary, status, verification_status, created_at, updated_at.
- payout_forecasts: id, merchant_id, source_transaction_id, currency, gross_amount, fee_amount, net_amount, expected_at, status, source_snapshot, created_at.
- payout_batches: id, batch_reference, currency, merchant_id, destination_id, destination_snapshot_cipher, status, item_count, total_gross, total_fees, total_net, created_by, approved_by, executed_by, scheduled_for, executed_at, external_transfer_reference, evidence_reference, notes.
- payout_batch_items: id, batch_id, payout_forecast_id, unique(payout_forecast_id) while batch is active/paid; item amount snapshot.
- payout_audit_events: append-only event record with actor, action, target, before/after snapshot, reason, timestamp.

Use numeric/decimal amounts and unique constraints. Use database transactions/row locks to prevent concurrent batch creation over the same release rows.

## Authorization
- Merchant can read/manage only their destinations and read only their forecasts/batches.
- Merchant cannot create, approve, execute or mark a batch paid.
- Master Admin permissions must be explicit server-side roles, not user-editable metadata.
- Record every admin operation and require reason for hold/reject/cancel.
