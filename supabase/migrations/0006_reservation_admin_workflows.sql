-- MBWAY.PRO reservation and admin workflow foundation.
-- All privileged RPCs derive identity from auth.uid(); no email/domain allowlists.
alter table public.reservations
  add column if not exists original_price_eur numeric(14,2),
  add column if not exists promotional_discount_eur numeric(14,2) not null default 0,
  add column if not exists pricing_campaign_id uuid references public.pricing_campaigns(id),
  add column if not exists campaign_identifier text,
  add column if not exists payment_method_requested text,
  add column if not exists payment_reviewed_by uuid references auth.users(id),
  add column if not exists payment_reviewed_at timestamptz,
  add column if not exists payment_review_notes text;

create table if not exists public.manual_payment_submissions (
  id uuid primary key default gen_random_uuid(),
  reservation_id uuid not null references public.reservations(id) on delete restrict,
  method text not null check (method in ('CRYPTO','IBAN')),
  expected_amount numeric(18,6) not null check (expected_amount > 0),
  expected_currency char(3) not null,
  received_amount numeric(18,6),
  received_currency char(3),
  proof_object_path text,
  payer_reference text,
  status text not null default 'SUBMITTED' check (status in ('SUBMITTED','UNDER_REVIEW','APPROVED','REJECTED')),
  submitted_by uuid not null references auth.users(id),
  reviewed_by uuid references auth.users(id),
  reviewed_at timestamptz,
  review_notes text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.manual_payment_submissions enable row level security;

create or replace function public.is_mbway_admin()
returns boolean language sql stable security definer set search_path = public, pg_temp
as $$ select exists(select 1 from public.admin_members a where a.user_id = auth.uid()); $$;
revoke all on function public.is_mbway_admin() from public, anon;
grant execute on function public.is_mbway_admin() to authenticated;

create or replace function public.create_merchant_reservation(p_tier_code text, p_quantity integer default 1)
returns jsonb language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_user uuid := auth.uid();
  v_merchant public.merchants%rowtype;
  v_tier public.tiers%rowtype;
  v_campaign public.pricing_campaigns%rowtype;
  v_price numeric(14,2);
  v_original numeric(14,2);
  v_discount numeric(14,2);
  v_reservation public.reservations%rowtype;
begin
  if v_user is null then raise exception 'AUTH_REQUIRED' using errcode='42501'; end if;
  if not exists(select 1 from auth.users u where u.id=v_user and u.email_confirmed_at is not null) then raise exception 'EMAIL_NOT_VERIFIED' using errcode='42501'; end if;
  if p_quantity is null or p_quantity < 1 or p_quantity > 20 then raise exception 'INVALID_QUANTITY' using errcode='22023'; end if;
  select m.* into v_merchant from public.merchants m join public.merchant_members mm on mm.merchant_id=m.id
   where mm.user_id=v_user and mm.role in ('OWNER','ADMIN') order by m.created_at asc limit 1;
  if not found then raise exception 'MERCHANT_NOT_FOUND' using errcode='P0002'; end if;
  if v_merchant.status not in ('DEMO','PENDING_ONBOARDING','RESERVATION_PENDING','RESERVATION_PAID') then raise exception 'MERCHANT_NOT_ELIGIBLE' using errcode='42501'; end if;
  select * into v_tier from public.tiers where code=p_tier_code and is_active=true;
  if not found then raise exception 'TIER_NOT_AVAILABLE' using errcode='P0002'; end if;
  v_original := v_tier.reservation_price_eur; v_price := v_original;
  select * into v_campaign from public.pricing_campaigns pc where pc.tier_code=p_tier_code and pc.is_active=true
   and (pc.starts_at is null or pc.starts_at<=now()) and (pc.ends_at is null or pc.ends_at>=now())
   order by pc.starts_at desc nulls last, pc.created_at desc limit 1;
  if found then v_price := v_campaign.promotional_price_eur; else v_campaign := null; end if;
  v_discount := greatest(v_original-v_price,0);
  insert into public.reservations(merchant_id,tier_code,quantity,price_eur,original_price_eur,promotional_discount_eur,
    pricing_campaign_id,campaign_identifier,charge_currency,charge_amount,status,billing_adapter)
  values(v_merchant.id,p_tier_code,p_quantity,v_price*p_quantity,v_original*p_quantity,v_discount*p_quantity,
    v_campaign.id,v_campaign.campaign_identifier,'EUR',v_price*p_quantity,'CREATED','NOT_SELECTED')
  returning * into v_reservation;
  update public.merchants set tier_code=p_tier_code,status='RESERVATION_PENDING',updated_at=now() where id=v_merchant.id;
  return jsonb_build_object('id',v_reservation.id,'status',v_reservation.status,'tier_code',v_reservation.tier_code,
    'quantity',v_reservation.quantity,'original_price_eur',v_reservation.original_price_eur,
    'discount_eur',v_reservation.promotional_discount_eur,'total_eur',v_reservation.price_eur,
    'campaign_identifier',v_reservation.campaign_identifier,'payment_state','METHOD_REQUIRED');
end;
$$;
revoke all on function public.create_merchant_reservation(text,integer) from public, anon;
grant execute on function public.create_merchant_reservation(text,integer) to authenticated;

create or replace function public.admin_list_reservations(p_status text default null)
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp
as $$
declare v_result jsonb;
begin
  if not public.is_mbway_admin() then raise exception 'ADMIN_REQUIRED' using errcode='42501'; end if;
  select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at desc),'[]'::jsonb) into v_result
  from (
    select r.id,r.created_at,r.status,r.tier_code,r.quantity,r.price_eur,r.original_price_eur,r.promotional_discount_eur,
      r.campaign_identifier,r.charge_currency,r.charge_amount,r.billing_adapter,r.payment_method_requested,r.paid_at,r.payment_reviewed_at,
      m.id as merchant_id,m.display_name,m.company_name,m.email,m.whatsapp,m.telegram,m.business_type,
      m.monthly_volume_band,m.operating_countries,m.status as merchant_status
    from public.reservations r join public.merchants m on m.id=r.merchant_id
    where p_status is null or r.status::text=p_status
  ) x;
  return v_result;
end;
$$;
revoke all on function public.admin_list_reservations(text) from public, anon;
grant execute on function public.admin_list_reservations(text) to authenticated;

create or replace function public.admin_mark_reservation_paid(p_reservation_id uuid,p_received_amount numeric,p_received_currency text,p_method text,p_reason text)
returns jsonb language plpgsql security definer set search_path = public, pg_temp
as $$
declare v_r public.reservations%rowtype; v_actor uuid:=auth.uid();
begin
  if not public.is_mbway_admin() then raise exception 'ADMIN_REQUIRED' using errcode='42501'; end if;
  if p_received_amount is null or p_received_amount<=0 or length(trim(coalesce(p_reason,'')))<8 then raise exception 'AMOUNT_AND_REASON_REQUIRED' using errcode='22023'; end if;
  if p_received_currency not in ('EUR','BRL','USD','USDT','USDC') then raise exception 'INVALID_CURRENCY' using errcode='22023'; end if;
  if p_method not in ('PIX','IBAN','CRYPTO') then raise exception 'INVALID_METHOD' using errcode='22023'; end if;
  select * into v_r from public.reservations where id=p_reservation_id for update;
  if not found then raise exception 'RESERVATION_NOT_FOUND' using errcode='P0002'; end if;
  if v_r.status not in ('CREATED','AWAITING_PAYMENT','PENDING_CONFIRMATION') then raise exception 'RESERVATION_NOT_PAYABLE' using errcode='22023'; end if;
  update public.reservations set status='PAID',paid_at=now(),payment_method_requested=p_method,payment_reviewed_by=v_actor,
    payment_reviewed_at=now(),payment_review_notes=left(p_reason,1000),
    provider_transaction_reference='MANUAL-VERIFIED-'||v_r.id::text,updated_at=now() where id=v_r.id;
  update public.merchants set status='PAID_PENDING_REVIEW',is_demo=true,updated_at=now() where id=v_r.merchant_id;
  insert into public.admin_audit_logs(actor_user_id,action,target_type,target_id,after_state,reason)
  values(v_actor,'RESERVATION_PAYMENT_VERIFIED','RESERVATION',v_r.id::text,
    jsonb_build_object('received_amount',p_received_amount,'received_currency',p_received_currency,'method',p_method),left(p_reason,1000));
  return jsonb_build_object('reservation_id',v_r.id,'status','PAID','merchant_status','PAID_PENDING_REVIEW');
end;
$$;
revoke all on function public.admin_mark_reservation_paid(uuid,numeric,text,text,text) from public, anon;
grant execute on function public.admin_mark_reservation_paid(uuid,numeric,text,text,text) to authenticated;

create or replace function public.admin_activate_merchant(p_merchant_id uuid,p_reason text)
returns jsonb language plpgsql security definer set search_path = public, pg_temp
as $$
declare v_actor uuid:=auth.uid(); v_merchant public.merchants%rowtype;
begin
  if not public.is_mbway_admin() then raise exception 'ADMIN_REQUIRED' using errcode='42501'; end if;
  if length(trim(coalesce(p_reason,'')))<8 then raise exception 'REASON_REQUIRED' using errcode='22023'; end if;
  select * into v_merchant from public.merchants where id=p_merchant_id for update;
  if not found then raise exception 'MERCHANT_NOT_FOUND' using errcode='P0002'; end if;
  if v_merchant.status<>'PAID_PENDING_REVIEW' or not exists(select 1 from public.reservations r where r.merchant_id=v_merchant.id and r.status='PAID') then
    raise exception 'PAYMENT_AND_REVIEW_REQUIRED' using errcode='42501';
  end if;
  update public.merchants set status='ACTIVE',is_demo=false,updated_at=now() where id=v_merchant.id;
  insert into public.admin_audit_logs(actor_user_id,action,target_type,target_id,before_state,after_state,reason)
  values(v_actor,'MERCHANT_ACTIVATED','MERCHANT',v_merchant.id::text,
    jsonb_build_object('status',v_merchant.status,'is_demo',v_merchant.is_demo),
    jsonb_build_object('status','ACTIVE','is_demo',false),left(p_reason,1000));
  return jsonb_build_object('merchant_id',v_merchant.id,'status','ACTIVE');
end;
$$;
revoke all on function public.admin_activate_merchant(uuid,text) from public, anon;
grant execute on function public.admin_activate_merchant(uuid,text) to authenticated;

create policy "members can read own manual payment submissions"
on public.manual_payment_submissions for select to authenticated
using (exists(select 1 from public.reservations r join public.merchant_members mm on mm.merchant_id=r.merchant_id
  where r.id=manual_payment_submissions.reservation_id and mm.user_id=auth.uid()));
