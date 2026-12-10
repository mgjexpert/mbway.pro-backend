-- MBWAY.PRO initial schema foundation
-- Run through Supabase migrations. Never add real credentials to this file.

create extension if not exists pgcrypto;

create type public.merchant_status as enum (
  'DEMO','PENDING_ONBOARDING','RESERVATION_PENDING','RESERVATION_PAID',
  'PAID_PENDING_REVIEW','ACTIVE','SUSPENDED','REJECTED'
);
create type public.provider_connection_status as enum (
  'DRAFT','VALIDATING','CONNECTED','WEBHOOK_SETUP_REQUIRED','DEGRADED','DISABLED','REVOKED'
);
create type public.payment_status as enum (
  'CREATED','PROCESSING','PENDING','SUCCEEDED','FAILED','CANCELLED','REFUNDED','PARTIALLY_REFUNDED','REQUIRES_ACTION'
);
create type public.reservation_status as enum (
  'CREATED','AWAITING_PAYMENT','PENDING_CONFIRMATION','PAID','FAILED','EXPIRED','CANCELLED','REFUNDED'
);
create type public.routing_strategy as enum ('SINGLE','THRESHOLD','WEIGHTED','MANUAL');

create table public.merchants (
  id uuid primary key default gen_random_uuid(),
  display_name text not null,
  legal_name text,
  company_name text,
  email text not null,
  phone text,
  whatsapp text,
  telegram text,
  business_type text,
  business_description text,
  monthly_volume_band text,
  operating_countries text[] not null default '{}',
  status public.merchant_status not null default 'PENDING_ONBOARDING',
  is_demo boolean not null default true,
  tier_code text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.merchant_members (
  merchant_id uuid not null references public.merchants(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null check (role in ('OWNER','ADMIN','FINANCE','DEVELOPER','VIEWER')),
  created_at timestamptz not null default now(),
  primary key (merchant_id,user_id)
);

create table public.admin_members (
  user_id uuid primary key references auth.users(id) on delete cascade,
  role text not null check (role in ('SUPER_ADMIN','PROVIDER_ADMIN','FINANCE_ADMIN','OPERATIONS_ADMIN','SUPPORT')),
  created_at timestamptz not null default now()
);

create table public.tiers (
  code text primary key,
  name text not null,
  reservation_price_eur numeric(14,2) not null check (reservation_price_eur >= 0),
  description text,
  commercial_fee_rate numeric(8,6),
  is_active boolean not null default true,
  terms_version text,
  created_at timestamptz not null default now()
);

create table public.reservations (
  id uuid primary key default gen_random_uuid(),
  merchant_id uuid not null references public.merchants(id),
  tier_code text not null references public.tiers(code),
  quantity integer not null default 1 check (quantity > 0),
  price_eur numeric(14,2) not null check (price_eur >= 0),
  fx_quote_id uuid,
  charge_currency char(3) not null,
  charge_amount numeric(18,6) not null,
  status public.reservation_status not null default 'CREATED',
  billing_adapter text not null,
  internal_billing_reference text unique,
  provider_transaction_reference text,
  paid_at timestamptz,
  expires_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.fx_quotes (
  id uuid primary key default gen_random_uuid(),
  base_currency char(3) not null,
  quote_currency char(3) not null,
  base_amount numeric(18,6) not null,
  rate numeric(24,12) not null check (rate > 0),
  quote_amount numeric(18,6) not null,
  source text not null,
  source_timestamp timestamptz,
  expires_at timestamptz not null,
  created_at timestamptz not null default now()
);

alter table public.reservations
  add constraint reservations_fx_quote_fk foreign key (fx_quote_id) references public.fx_quotes(id);

-- Provider connections are internal-only. Secret values must be envelope-encrypted before insert.
create table public.provider_connections (
  id uuid primary key default gen_random_uuid(),
  provider_type text not null,
  account_label text not null,
  internal_notes text,
  provider_account_id text,
  legal_entity_reference text,
  secret_ciphertext text not null,
  encryption_key_version text not null,
  publishable_key text,
  webhook_endpoint_id text,
  webhook_secret_ciphertext text,
  country_code char(2),
  default_currency char(3),
  supported_currencies text[] not null default '{}',
  payment_methods jsonb not null default '[]'::jsonb,
  capabilities jsonb not null default '{}'::jsonb,
  connection_status public.provider_connection_status not null default 'DRAFT',
  last_health_check_at timestamptz,
  last_balance_sync_at timestamptz,
  balance_snapshot jsonb,
  created_by uuid references auth.users(id),
  updated_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.routing_policies (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  scope text not null check (scope in ('GLOBAL','TIER','MERCHANT')),
  tier_code text references public.tiers(code),
  merchant_id uuid references public.merchants(id),
  currency char(3),
  payment_method text,
  strategy public.routing_strategy not null,
  rules jsonb not null default '{}'::jsonb,
  priority integer not null default 100,
  version integer not null default 1,
  is_active boolean not null default true,
  created_by uuid references auth.users(id),
  updated_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.routing_policy_targets (
  id uuid primary key default gen_random_uuid(),
  policy_id uuid not null references public.routing_policies(id) on delete cascade,
  provider_connection_id uuid not null references public.provider_connections(id),
  priority integer not null default 1,
  weight numeric(8,6),
  threshold_amount numeric(18,6),
  threshold_currency char(3),
  created_at timestamptz not null default now(),
  unique(policy_id,provider_connection_id)
);

create table public.payments (
  id uuid primary key default gen_random_uuid(),
  merchant_id uuid not null references public.merchants(id),
  merchant_reference text,
  amount numeric(18,6) not null check (amount > 0),
  currency char(3) not null,
  status public.payment_status not null default 'CREATED',
  customer_data jsonb not null default '{}'::jsonb,
  metadata jsonb not null default '{}'::jsonb,
  idempotency_key text not null,
  succeeded_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(merchant_id,idempotency_key)
);

create table public.routing_decisions (
  id uuid primary key default gen_random_uuid(),
  payment_id uuid not null references public.payments(id),
  provider_connection_id uuid not null references public.provider_connections(id),
  policy_id uuid references public.routing_policies(id),
  policy_version integer,
  strategy public.routing_strategy not null,
  decision_reason text not null,
  eligibility_snapshot jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create table public.payment_attempts (
  id uuid primary key default gen_random_uuid(),
  payment_id uuid not null references public.payments(id),
  routing_decision_id uuid not null references public.routing_decisions(id),
  internal_provider_reference text,
  status public.payment_status not null default 'PROCESSING',
  request_id text,
  response_summary jsonb not null default '{}'::jsonb,
  error_code_internal text,
  started_at timestamptz not null default now(),
  completed_at timestamptz
);

create table public.webhook_inbox (
  id uuid primary key default gen_random_uuid(),
  source_adapter text not null,
  external_event_id text,
  event_type text not null,
  payload jsonb not null,
  signature_verified boolean,
  processing_status text not null default 'RECEIVED',
  received_at timestamptz not null default now(),
  processed_at timestamptz,
  error_internal text,
  unique(source_adapter,external_event_id)
);

create table public.ledger_accounts (
  id uuid primary key default gen_random_uuid(),
  owner_type text not null check (owner_type in ('PLATFORM','MERCHANT','PROVIDER_CLEARING','RESERVE')),
  owner_id uuid,
  currency char(3) not null,
  account_code text not null,
  created_at timestamptz not null default now()
);

create table public.ledger_transactions (
  id uuid primary key default gen_random_uuid(),
  source_type text not null,
  source_id uuid not null,
  description text not null,
  effective_at timestamptz not null default now(),
  created_at timestamptz not null default now()
);

create table public.ledger_entries (
  id uuid primary key default gen_random_uuid(),
  ledger_transaction_id uuid not null references public.ledger_transactions(id),
  ledger_account_id uuid not null references public.ledger_accounts(id),
  direction text not null check (direction in ('DEBIT','CREDIT')),
  amount numeric(18,6) not null check (amount > 0),
  currency char(3) not null,
  created_at timestamptz not null default now()
);

create table public.admin_audit_logs (
  id uuid primary key default gen_random_uuid(),
  actor_user_id uuid references auth.users(id),
  action text not null,
  target_type text not null,
  target_id text,
  before_state jsonb,
  after_state jsonb,
  reason text,
  created_at timestamptz not null default now()
);

create index merchants_status_idx on public.merchants(status);
create index reservations_merchant_idx on public.reservations(merchant_id,created_at desc);
create index payments_merchant_idx on public.payments(merchant_id,created_at desc);
create index payment_attempts_payment_idx on public.payment_attempts(payment_id);
create index routing_policies_lookup_idx on public.routing_policies(scope,is_active,priority);
create index webhook_inbox_pending_idx on public.webhook_inbox(processing_status,received_at);
create index ledger_entries_account_idx on public.ledger_entries(ledger_account_id,created_at);

-- Enable RLS. Internal/admin tables receive no client policies: access them only through trusted server-side service credentials.
alter table public.merchants enable row level security;
alter table public.merchant_members enable row level security;
alter table public.admin_members enable row level security;
alter table public.tiers enable row level security;
alter table public.reservations enable row level security;
alter table public.fx_quotes enable row level security;
alter table public.provider_connections enable row level security;
alter table public.routing_policies enable row level security;
alter table public.routing_policy_targets enable row level security;
alter table public.payments enable row level security;
alter table public.routing_decisions enable row level security;
alter table public.payment_attempts enable row level security;
alter table public.webhook_inbox enable row level security;
alter table public.ledger_accounts enable row level security;
alter table public.ledger_transactions enable row level security;
alter table public.ledger_entries enable row level security;
alter table public.admin_audit_logs enable row level security;

create policy "members can read their merchant"
on public.merchants for select to authenticated
using (exists (
  select 1 from public.merchant_members mm
  where mm.merchant_id = merchants.id and mm.user_id = auth.uid()
));

create policy "members can read their membership"
on public.merchant_members for select to authenticated
using (user_id = auth.uid());

create policy "authenticated users can read active tiers"
on public.tiers for select to authenticated
using (is_active = true);

create policy "members can read their reservations"
on public.reservations for select to authenticated
using (exists (
  select 1 from public.merchant_members mm
  where mm.merchant_id = reservations.merchant_id and mm.user_id = auth.uid()
));

create policy "members can read their payments"
on public.payments for select to authenticated
using (exists (
  select 1 from public.merchant_members mm
  where mm.merchant_id = payments.merchant_id and mm.user_id = auth.uid()
));

-- No client-side policies are intentionally defined for provider connections, routing, attempts,
-- webhooks, FX quote internals, ledger and audit data. Access them through authorised backend APIs.
