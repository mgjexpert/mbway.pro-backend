-- Merchant API keys: hash-only storage, one-time plaintext issuance, tenant-scoped.
create table if not exists public.merchant_api_keys (
  id uuid primary key default gen_random_uuid(),
  merchant_id uuid not null references public.merchants(id) on delete cascade,
  label text not null default 'Production API key',
  key_prefix text not null,
  key_hash char(64) not null unique,
  status text not null default 'ACTIVE' check (status in ('ACTIVE','REVOKED')),
  created_by uuid references auth.users(id),
  last_used_at timestamptz,
  revoked_at timestamptz,
  created_at timestamptz not null default now()
);
create index if not exists merchant_api_keys_merchant_idx on public.merchant_api_keys(merchant_id,status,created_at desc);
alter table public.merchant_api_keys enable row level security;
revoke all on public.merchant_api_keys from anon, authenticated;
