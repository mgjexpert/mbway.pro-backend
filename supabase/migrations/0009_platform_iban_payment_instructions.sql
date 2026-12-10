-- Store platform IBAN instructions privately and expose them only to the owner of a pending reservation.
create table if not exists public.platform_payment_instructions (
  id uuid primary key default gen_random_uuid(),
  method text not null check (method in ('IBAN')),
  beneficiary_name text not null,
  iban text not null,
  bic_swift text not null,
  bank_name text not null,
  country_code char(2) not null,
  currency char(3) not null default 'EUR',
  payment_reference_prefix text not null default 'MBWAY',
  is_active boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.platform_payment_instructions enable row level security;
revoke all on public.platform_payment_instructions from anon, authenticated;
create unique index if not exists platform_payment_instructions_one_active_iban
  on public.platform_payment_instructions(method) where is_active=true;

create or replace function public.get_reservation_bank_details(p_reservation_id uuid)
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp
as $$
declare v_r public.reservations%rowtype; v_bank public.platform_payment_instructions%rowtype;
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED' using errcode='42501'; end if;
  select r.* into v_r
  from public.reservations r
  join public.merchant_members mm on mm.merchant_id=r.merchant_id
  where r.id=p_reservation_id and mm.user_id=auth.uid() and mm.role in ('OWNER','ADMIN')
  order by mm.created_at asc limit 1;
  if not found then raise exception 'RESERVATION_NOT_FOUND' using errcode='P0002'; end if;
  if v_r.status not in ('CREATED','AWAITING_PAYMENT','PENDING_CONFIRMATION') then
    raise exception 'RESERVATION_NOT_PAYABLE' using errcode='22023';
  end if;
  select * into v_bank from public.platform_payment_instructions
   where method='IBAN' and is_active=true and currency=v_r.charge_currency limit 1;
  if not found then raise exception 'BANK_TRANSFER_NOT_AVAILABLE' using errcode='P0002'; end if;
  return jsonb_build_object(
    'method','IBAN','beneficiary_name',v_bank.beneficiary_name,'iban',v_bank.iban,
    'bic_swift',v_bank.bic_swift,'bank_name',v_bank.bank_name,'country_code',v_bank.country_code,
    'currency',v_bank.currency,'amount',v_r.charge_amount,
    'reference',coalesce(v_r.internal_billing_reference,'MBWAY-'||upper(replace(v_r.id::text,'-',''))),
    'reservation_id',v_r.id
  );
end;
$$;
revoke all on function public.get_reservation_bank_details(uuid) from public, anon;
grant execute on function public.get_reservation_bank_details(uuid) to authenticated;

insert into public.platform_payment_instructions(method,beneficiary_name,iban,bic_swift,bank_name,country_code,currency,payment_reference_prefix,is_active)
values ('IBAN','MGJ Expert LTD','EE617777000166893634','LHVBEE22','AS LHV Pank','EE','EUR','MBWAY',true)
on conflict do nothing;
