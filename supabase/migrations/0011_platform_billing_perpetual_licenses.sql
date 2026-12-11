-- MBWAY.PRO MVP real billing, perpetual licenses and immediate activation.
-- Applied to the production Supabase project as migration 0011.
create table if not exists public.platform_orders (
  id uuid primary key default gen_random_uuid(),
  buyer_user_id uuid not null references auth.users(id) on delete restrict,
  merchant_id uuid not null references public.merchants(id) on delete restrict,
  status text not null default 'PENDING_PAYMENT' check (status in ('PENDING_PAYMENT','PAID','CANCELLED','EXPIRED','REFUNDED')),
  currency char(3) not null default 'BRL',
  base_currency char(3) not null default 'EUR',
  base_amount numeric(14,2) not null check (base_amount > 0),
  discount_amount numeric(14,2) not null default 0 check (discount_amount >= 0),
  final_amount_eur numeric(14,2) not null check (final_amount_eur > 0),
  fx_rate numeric(24,12) not null check (fx_rate > 0),
  fx_source text not null,
  fx_quoted_at timestamptz not null,
  amount_brl numeric(18,2) not null check (amount_brl > 0),
  description text not null,
  paid_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists platform_orders_buyer_idx on public.platform_orders(buyer_user_id,created_at desc);
create index if not exists platform_orders_merchant_idx on public.platform_orders(merchant_id,created_at desc);

create table if not exists public.platform_order_items (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.platform_orders(id) on delete restrict,
  tier_code text not null references public.tiers(code),
  tier_name text not null,
  quantity integer not null default 1 check (quantity = 1),
  unit_price_eur numeric(14,2) not null,
  discount_eur numeric(14,2) not null default 0,
  final_price_eur numeric(14,2) not null,
  terms_version text,
  commercial_config_snapshot jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  unique(order_id)
);

create table if not exists public.platform_payments (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.platform_orders(id) on delete restrict,
  provider text not null default 'MISTIC_PAY',
  status text not null default 'PENDING' check (status in ('PENDING','VERIFYING','CONFIRMED','FAILED','REFUNDED','PARTIALLY_REFUNDED')),
  provider_transaction_id text,
  client_transaction_id text not null unique,
  amount numeric(18,2) not null,
  currency char(3) not null default 'BRL',
  pix_copy_paste text,
  pix_qr_code_base64 text,
  pix_qr_code_url text,
  provider_payload jsonb not null default '{}'::jsonb,
  webhook_token_hash text,
  confirmed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(provider,provider_transaction_id)
);
create index if not exists platform_payments_order_idx on public.platform_payments(order_id,created_at desc);

create table if not exists public.licenses (
  id uuid primary key default gen_random_uuid(),
  public_code text not null unique,
  order_id uuid not null unique references public.platform_orders(id) on delete restrict,
  order_item_id uuid not null unique references public.platform_order_items(id) on delete restrict,
  buyer_user_id uuid not null references auth.users(id) on delete restrict,
  merchant_id uuid not null references public.merchants(id) on delete restrict,
  tier_code text not null references public.tiers(code),
  status text not null default 'ACTIVE' check (status in ('PENDING','ACTIVE','SUSPENDED','REVOKED')),
  is_perpetual boolean not null default true,
  activated_at timestamptz,
  expires_at timestamptz,
  created_at timestamptz not null default now(),
  check (is_perpetual = false or expires_at is null)
);
create index if not exists licenses_buyer_idx on public.licenses(buyer_user_id,created_at desc);
create index if not exists licenses_merchant_idx on public.licenses(merchant_id,status);

create table if not exists public.merchant_entitlements (
  id uuid primary key default gen_random_uuid(),
  license_id uuid not null unique references public.licenses(id) on delete restrict,
  merchant_id uuid not null references public.merchants(id) on delete restrict,
  tier_code text not null references public.tiers(code),
  processing_enabled boolean not null default true,
  entitlements jsonb not null default '{}'::jsonb,
  activated_at timestamptz not null default now(),
  created_at timestamptz not null default now()
);
create index if not exists merchant_entitlements_merchant_idx on public.merchant_entitlements(merchant_id,processing_enabled);

alter table public.merchants add column if not exists processing_enabled boolean not null default false;
alter table public.provider_connections add column if not exists merchant_id uuid references public.merchants(id) on delete cascade;
create index if not exists provider_connections_merchant_idx on public.provider_connections(merchant_id,connection_status);

alter table public.platform_orders enable row level security;
alter table public.platform_order_items enable row level security;
alter table public.platform_payments enable row level security;
alter table public.licenses enable row level security;
alter table public.merchant_entitlements enable row level security;
revoke all on public.platform_orders, public.platform_order_items, public.platform_payments, public.licenses, public.merchant_entitlements from anon, authenticated;

create or replace function public.confirm_platform_payment(
  p_payment_id uuid,p_provider_transaction_id text,p_verified_amount numeric,p_verified_currency text,
  p_provider_payload jsonb default '{}'::jsonb
) returns jsonb language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_payment public.platform_payments%rowtype;
  v_order public.platform_orders%rowtype;
  v_item public.platform_order_items%rowtype;
  v_license public.licenses%rowtype;
  v_entitlements jsonb;
begin
  if coalesce(current_setting('request.jwt.claim.role', true),'') <> 'service_role' then
    raise exception 'SERVICE_ROLE_REQUIRED' using errcode='42501';
  end if;
  select * into v_payment from public.platform_payments where id=p_payment_id for update;
  if not found then raise exception 'PAYMENT_NOT_FOUND' using errcode='P0002'; end if;
  select * into v_order from public.platform_orders where id=v_payment.order_id for update;
  if not found then raise exception 'ORDER_NOT_FOUND' using errcode='P0002'; end if;
  if upper(coalesce(p_verified_currency,'')) <> v_payment.currency::text
     or abs(coalesce(p_verified_amount,0)-v_payment.amount) > 0.01 then
    raise exception 'VERIFIED_PAYMENT_AMOUNT_MISMATCH' using errcode='22023';
  end if;
  if v_payment.status='CONFIRMED' and v_order.status='PAID' then
    select * into v_license from public.licenses where order_id=v_order.id;
    return jsonb_build_object('status','already_confirmed','order_id',v_order.id,'license_id',v_license.id,'license_code',v_license.public_code);
  end if;
  if v_order.status <> 'PENDING_PAYMENT' then raise exception 'ORDER_NOT_PAYABLE' using errcode='22023'; end if;
  select * into v_item from public.platform_order_items where order_id=v_order.id;
  if not found then raise exception 'ORDER_ITEM_NOT_FOUND' using errcode='P0002'; end if;
  select commercial_config into v_entitlements from public.tiers where code=v_item.tier_code;
  update public.platform_payments set status='CONFIRMED',
    provider_transaction_id=coalesce(nullif(p_provider_transaction_id,''),provider_transaction_id),
    provider_payload=coalesce(p_provider_payload,'{}'::jsonb),confirmed_at=now(),updated_at=now()
  where id=v_payment.id;
  update public.platform_orders set status='PAID',paid_at=now(),updated_at=now() where id=v_order.id;
  insert into public.licenses(public_code,order_id,order_item_id,buyer_user_id,merchant_id,tier_code,status,is_perpetual,activated_at)
  values('MBP-LIC-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,12)),
    v_order.id,v_item.id,v_order.buyer_user_id,v_order.merchant_id,v_item.tier_code,'ACTIVE',true,now())
  on conflict(order_id) do update set status='ACTIVE',activated_at=coalesce(public.licenses.activated_at,now())
  returning * into v_license;
  insert into public.merchant_entitlements(license_id,merchant_id,tier_code,processing_enabled,entitlements)
  values(v_license.id,v_order.merchant_id,v_item.tier_code,true,coalesce(v_entitlements,'{}'::jsonb))
  on conflict(license_id) do update set processing_enabled=true;
  update public.merchants set tier_code=v_item.tier_code,status='ACTIVE',is_demo=false,processing_enabled=true,updated_at=now()
  where id=v_order.merchant_id;
  insert into public.admin_audit_logs(actor_user_id,action,target_type,target_id,after_state,reason)
  values(null,'PLATFORM_PAYMENT_CONFIRMED','PLATFORM_ORDER',v_order.id::text,
    jsonb_build_object('payment_id',v_payment.id,'license_id',v_license.id,'license_code',v_license.public_code,
      'merchant_id',v_order.merchant_id,'tier_code',v_item.tier_code,'processing_enabled',true),
    'Automatic activation after independently verified MisticPay payment');
  return jsonb_build_object('status','confirmed','order_id',v_order.id,'license_id',v_license.id,
    'license_code',v_license.public_code,'merchant_id',v_order.merchant_id,'merchant_status','ACTIVE',
    'processing_enabled',true,'tier_code',v_item.tier_code);
end;
$$;
revoke all on function public.confirm_platform_payment(uuid,text,numeric,text,jsonb) from public, anon, authenticated;
grant execute on function public.confirm_platform_payment(uuid,text,numeric,text,jsonb) to service_role;
