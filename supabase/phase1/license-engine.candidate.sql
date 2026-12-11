-- Phase 1 candidate; validate on isolated PostgreSQL before generating a Supabase migration.
-- Existing single-item purchases remain valid; no payment provider is invoked by SQL.
alter table public.platform_order_items
  drop constraint platform_order_items_order_id_key,
  drop constraint platform_order_items_quantity_check,
  add constraint platform_order_items_quantity_check check (quantity between 1 and 20),
  add constraint platform_order_items_order_tier_key unique(order_id,tier_code);

alter table public.licenses
  drop constraint licenses_order_id_key,
  drop constraint licenses_order_item_id_key,
  add column unit_index integer not null default 1 check(unit_index between 1 and 20),
  add column account_reference text not null default ('MBP-ACC-' || upper(replace(gen_random_uuid()::text,'-',''))),
  add constraint licenses_item_unit_key unique(order_item_id,unit_index),
  add constraint licenses_account_reference_key unique(account_reference),
  add constraint licenses_id_merchant_key unique(id,merchant_id);
create index licenses_order_id_idx on public.licenses(order_id);

alter table public.platform_payments add column last_reconcile_at timestamptz;

alter table public.merchant_api_keys
  add column license_id uuid,
  add constraint merchant_api_keys_license_merchant_fkey foreign key(license_id,merchant_id) references public.licenses(id,merchant_id) on delete restrict;
create index merchant_api_keys_license_idx on public.merchant_api_keys(license_id);
create unique index merchant_api_keys_one_active_per_license on public.merchant_api_keys(license_id)
  where status='ACTIVE' and license_id is not null;

-- A checkout operation uses a client-generated UUID that remains stable for retries.
-- Catalog prices are determined inside the transaction, not accepted from the browser.
create function public.create_license_checkout(
  p_order_id uuid,p_buyer_user_id uuid,p_merchant_id uuid,p_items jsonb,
  p_fx_rate numeric,p_webhook_token_hash text
) returns jsonb language plpgsql security invoker set search_path = public,pg_temp
as $$
declare
  v_order public.platform_orders%rowtype;
  v_payment public.platform_payments%rowtype;
  v_item record;
  v_count integer;
  v_base numeric(14,2);
  v_final numeric(14,2);
  v_brl numeric(18,2);
  v_cart jsonb;
  v_existing jsonb;
begin
  if p_order_id is null or p_buyer_user_id is null or p_merchant_id is null
     or p_fx_rate is null or p_fx_rate<=0 or p_fx_rate>1000
     or p_webhook_token_hash is null or p_webhook_token_hash !~ '^[a-f0-9]{64}$'
     or jsonb_typeof(p_items) is distinct from 'array' then
    raise exception 'INVALID_CHECKOUT' using errcode='22023';
  end if;
  if jsonb_array_length(p_items) not between 1 and 20 then
    raise exception 'INVALID_CART' using errcode='22023';
  end if;
  if exists(select 1 from jsonb_array_elements(p_items) j
      where jsonb_typeof(j) is distinct from 'object'
      or coalesce(j->>'tier_code','') !~ '^[A-Z0-9_]{3,40}$'
      or coalesce(j->>'quantity','') !~ '^([1-9]|1[0-9]|20)$') then
    raise exception 'INVALID_CART' using errcode='22023';
  end if;
  if not exists(select 1 from public.merchant_members
    where merchant_id=p_merchant_id and user_id=p_buyer_user_id and role='OWNER') then
    raise exception 'MERCHANT_OWNER_REQUIRED' using errcode='42501';
  end if;
  if exists(select 1 from public.merchants where id=p_merchant_id and status::text in ('SUSPENDED','REJECTED')) then
    raise exception 'MERCHANT_RESTRICTED' using errcode='42501';
  end if;
  select sum(q)::integer,jsonb_agg(jsonb_build_object('tier_code',code,'quantity',q) order by code)
    into v_count,v_cart from (
      select j->>'tier_code' code,sum((j->>'quantity')::integer)::integer q
      from jsonb_array_elements(p_items) j group by 1
    ) grouped;
  if v_count not between 1 and 20 then raise exception 'INVALID_QUANTITY' using errcode='22023'; end if;
  perform pg_advisory_xact_lock(hashtextextended(p_order_id::text,0));
  select * into v_order from public.platform_orders where id=p_order_id;
  if found then
    if v_order.buyer_user_id<>p_buyer_user_id or v_order.merchant_id<>p_merchant_id then
      raise exception 'ORDER_NOT_FOUND' using errcode='42501';
    end if;
    select jsonb_agg(jsonb_build_object('tier_code',tier_code,'quantity',quantity) order by tier_code)
      into v_existing from public.platform_order_items where order_id=p_order_id;
    if v_existing is distinct from v_cart then raise exception 'IDEMPOTENCY_CONFLICT' using errcode='22023'; end if;
    select * into strict v_payment from public.platform_payments where order_id=p_order_id;
    return jsonb_build_object('created',false,'order_id',v_order.id,'payment_id',v_payment.id,
      'status',v_order.status,'payment_status',v_payment.status,'amount_eur',v_order.final_amount_eur,
      'amount_brl',v_order.amount_brl,'fx_rate',v_order.fx_rate,'client_reference',v_payment.client_transaction_id,
      'pix',jsonb_build_object('copy_paste',v_payment.pix_copy_paste,'qr_code_base64',v_payment.pix_qr_code_base64,'qr_code_url',v_payment.pix_qr_code_url));
  end if;
  -- Hold catalog snapshot for a single statement; every requested tier must have one valid price.
  create temporary table if not exists phase1_checkout_snapshot(
    tier_code text primary key,tier_name text,quantity integer,original numeric(14,2),
    final numeric(14,2),terms_version text,commercial_config jsonb
  ) on commit drop;
  truncate pg_temp.phase1_checkout_snapshot;
  insert into pg_temp.phase1_checkout_snapshot
    select p.code,p.name,(j->>'quantity')::integer,p.original_price_eur,p.current_price_eur,t.terms_version,t.commercial_config
    from jsonb_array_elements(v_cart) j join public.public_catalog p on p.code=j->>'tier_code'
    join public.tiers t on t.code=p.code
    where t.is_active and p.current_price_eur>0 and p.original_price_eur>=p.current_price_eur;
  if (select count(*) from pg_temp.phase1_checkout_snapshot)<>jsonb_array_length(v_cart) then
    raise exception 'PLAN_NOT_AVAILABLE' using errcode='22023';
  end if;
  select sum(original*quantity),sum(final*quantity) into v_base,v_final from pg_temp.phase1_checkout_snapshot;
  v_brl:=round(v_final*p_fx_rate,2);
  if v_brl<=0 then raise exception 'INVALID_AMOUNT' using errcode='22023'; end if;
  insert into public.platform_orders(id,buyer_user_id,merchant_id,status,currency,base_currency,base_amount,discount_amount,final_amount_eur,fx_rate,fx_source,fx_quoted_at,amount_brl,description)
    values(p_order_id,p_buyer_user_id,p_merchant_id,'PENDING_PAYMENT','BRL','EUR',v_base,v_base-v_final,v_final,p_fx_rate,'open.er-api.com',now(),v_brl,'MBWAY.PRO permanent licenses');
  insert into public.platform_order_items(order_id,tier_code,tier_name,quantity,unit_price_eur,discount_eur,final_price_eur,terms_version,commercial_config_snapshot)
    select p_order_id,tier_code,tier_name,quantity,original,original-final,final,terms_version,coalesce(commercial_config,'{}'::jsonb)
    from pg_temp.phase1_checkout_snapshot;
  insert into public.platform_payments(order_id,provider,status,client_transaction_id,amount,currency,webhook_token_hash)
    values(p_order_id,'MISTIC_PAY','VERIFYING','MBP-'||p_order_id::text,v_brl,'BRL',p_webhook_token_hash)
    returning * into v_payment;
  return jsonb_build_object('created',true,'order_id',p_order_id,'payment_id',v_payment.id,'status','PENDING_PAYMENT',
    'payment_status','VERIFYING','amount_eur',v_final,'amount_brl',v_brl,'fx_rate',p_fx_rate,'client_reference',v_payment.client_transaction_id);
end;
$$;
revoke all on function public.create_license_checkout(uuid,uuid,uuid,jsonb,numeric,text) from public,anon,authenticated;
grant execute on function public.create_license_checkout(uuid,uuid,uuid,jsonb,numeric,text) to service_role;

-- Existing signature remains compatible with the current MisticPay adapter.
create or replace function public.confirm_platform_payment(
  p_payment_id uuid,p_provider_transaction_id text,p_verified_amount numeric,p_verified_currency text,
  p_provider_payload jsonb default '{}'::jsonb
) returns jsonb language plpgsql security invoker set search_path=public,pg_temp
as $$
declare
  v_payment public.platform_payments%rowtype;
  v_order public.platform_orders%rowtype;
  v_ids jsonb;
  v_total integer;
begin
  select * into strict v_payment from public.platform_payments where id=p_payment_id for update;
  select * into strict v_order from public.platform_orders where id=v_payment.order_id for update;
  if p_provider_transaction_id is null or btrim(p_provider_transaction_id)=''
     or (v_payment.provider_transaction_id is not null and v_payment.provider_transaction_id<>p_provider_transaction_id)
     or upper(coalesce(p_verified_currency,''))<>v_payment.currency::text
     or p_verified_amount is distinct from v_payment.amount
     or v_payment.currency::text<>v_order.currency::text
     or v_payment.amount<>v_order.amount_brl then
    raise exception 'VERIFIED_PAYMENT_MISMATCH' using errcode='22023';
  end if;
  if v_payment.status='CONFIRMED' and v_order.status='PAID' then
    select coalesce(jsonb_agg(id order by id),'[]'::jsonb) into v_ids from public.licenses where order_id=v_order.id;
    return jsonb_build_object('status','already_confirmed','order_id',v_order.id,'license_ids',v_ids);
  end if;
  if v_order.status<>'PENDING_PAYMENT' or v_payment.status not in ('PENDING','VERIFYING','FAILED') then
    raise exception 'ORDER_NOT_PAYABLE' using errcode='22023';
  end if;
  select coalesce(sum(quantity),0)::integer into v_total from public.platform_order_items where order_id=v_order.id;
  if v_total not between 1 and 20 then raise exception 'ORDER_ITEMS_INVALID' using errcode='22023'; end if;
  if exists(select 1 from public.platform_order_items where order_id=v_order.id and
    (unit_price_eur<=0 or final_price_eur<=0 or discount_eur<0 or unit_price_eur-discount_eur<>final_price_eur))
    or (select sum(final_price_eur*quantity) from public.platform_order_items where order_id=v_order.id) is distinct from v_order.final_amount_eur then
    raise exception 'ORDER_TOTAL_MISMATCH' using errcode='22023';
  end if;
  insert into public.licenses(public_code,order_id,order_item_id,buyer_user_id,merchant_id,tier_code,status,is_perpetual,activated_at,unit_index)
    select 'MBP-LIC-'||upper(replace(gen_random_uuid()::text,'-','')),v_order.id,i.id,
      v_order.buyer_user_id,v_order.merchant_id,i.tier_code,'ACTIVE',true,now(),u.n
    from public.platform_order_items i cross join lateral generate_series(1,i.quantity) u(n)
    where i.order_id=v_order.id;
  insert into public.merchant_entitlements(license_id,merchant_id,tier_code,processing_enabled,entitlements)
    select l.id,l.merchant_id,l.tier_code,false,i.commercial_config_snapshot
      from public.licenses l join public.platform_order_items i on i.id=l.order_item_id where l.order_id=v_order.id;
  update public.platform_payments set status='CONFIRMED',provider_transaction_id=p_provider_transaction_id,
    provider_payload=coalesce(p_provider_payload,'{}'::jsonb),confirmed_at=now(),updated_at=now() where id=v_payment.id;
  update public.platform_orders set status='PAID',paid_at=now(),updated_at=now() where id=v_order.id;
  update public.merchants set status=case when status::text in ('SUSPENDED','REJECTED') then status else 'ACTIVE' end,is_demo=false,processing_enabled=false,updated_at=now()
    where id=v_order.merchant_id;
  select jsonb_agg(id order by id) into v_ids from public.licenses where order_id=v_order.id;
  insert into public.admin_audit_logs(actor_user_id,action,target_type,target_id,after_state,reason)
    values(null,'PLATFORM_PAYMENT_CONFIRMED','PLATFORM_ORDER',v_order.id::text,
      jsonb_build_object('payment_id',v_payment.id,'license_ids',v_ids,'merchant_id',v_order.merchant_id),
      'Verified license billing; customer payment processing remains disabled');
  return jsonb_build_object('status','confirmed','order_id',v_order.id,'license_ids',v_ids);
end;
$$;
revoke all on function public.confirm_platform_payment(uuid,text,numeric,text,jsonb) from public,anon,authenticated;
grant execute on function public.confirm_platform_payment(uuid,text,numeric,text,jsonb) to service_role;

-- Issue or rotate exactly one active key, with DB ownership checks and atomic revocation.
create function public.rotate_license_api_key(
  p_license_id uuid,p_merchant_id uuid,p_actor uuid,p_key_hash text,p_key_prefix text,p_label text
) returns jsonb language plpgsql security invoker set search_path=public,pg_temp
as $$
declare v_license public.licenses%rowtype; v_key public.merchant_api_keys%rowtype;
begin
  if not exists(select 1 from public.merchant_members where merchant_id=p_merchant_id and user_id=p_actor and role='OWNER') then
    raise exception 'MERCHANT_OWNER_REQUIRED' using errcode='42501';
  end if;
  if not exists(select 1 from public.merchants where id=p_merchant_id and status='ACTIVE') then
    raise exception 'MERCHANT_NOT_ACTIVE' using errcode='42501';
  end if;
  select * into v_license from public.licenses where id=p_license_id and merchant_id=p_merchant_id for update;
  if not found or v_license.status<>'ACTIVE' then raise exception 'LICENSE_NOT_ACTIVE' using errcode='42501'; end if;
  if not exists(select 1 from public.platform_orders where id=v_license.order_id and status='PAID') then
    raise exception 'LICENSE_NOT_PAID' using errcode='42501';
  end if;
  if p_key_hash is null or p_key_hash !~ '^[a-f0-9]{64}$'
    or p_key_prefix is null or length(p_key_prefix) not between 12 and 24 then
    raise exception 'INVALID_KEY_METADATA' using errcode='22023';
  end if;
  update public.merchant_api_keys set status='REVOKED',revoked_at=now()
    where license_id=p_license_id and status='ACTIVE';
  insert into public.merchant_api_keys(merchant_id,license_id,key_hash,key_prefix,label,status,created_by)
    values(p_merchant_id,p_license_id,p_key_hash,p_key_prefix,left(coalesce(nullif(p_label,''),'License API key'),80),'ACTIVE',p_actor)
    returning * into v_key;
  insert into public.admin_audit_logs(actor_user_id,action,target_type,target_id,after_state,reason)
    values(p_actor,'LICENSE_API_KEY_ROTATED','LICENSE',p_license_id::text,jsonb_build_object('key_id',v_key.id,'merchant_id',p_merchant_id),'Authenticated owner key issuance');
  return jsonb_build_object('id',v_key.id,'license_id',p_license_id,'key_prefix',v_key.key_prefix,'label',v_key.label,'status',v_key.status,'created_at',v_key.created_at);
end;
$$;
revoke all on function public.rotate_license_api_key(uuid,uuid,uuid,text,text,text) from public,anon,authenticated;
grant execute on function public.rotate_license_api_key(uuid,uuid,uuid,text,text,text) to service_role;

-- Permit at most one independent provider reconciliation per order every 30 seconds.
-- No client can invoke this RPC directly.
create function public.claim_license_reconciliation(p_order_id uuid,p_buyer_user_id uuid,p_merchant_id uuid)
returns jsonb language plpgsql security invoker set search_path=public,pg_temp
as $$
declare v_payment public.platform_payments%rowtype;
begin
  if not exists(select 1 from public.platform_orders where id=p_order_id
    and buyer_user_id=p_buyer_user_id and merchant_id=p_merchant_id and status='PENDING_PAYMENT') then
    return null;
  end if;
  update public.platform_payments set last_reconcile_at=now()
    where order_id=p_order_id and provider='MISTIC_PAY' and status in ('PENDING','VERIFYING','FAILED')
    and (last_reconcile_at is null or last_reconcile_at<now()-interval '30 seconds')
    returning * into v_payment;
  if not found then return null; end if;
  return jsonb_build_object('id',v_payment.id,'provider_transaction_id',v_payment.provider_transaction_id,
    'client_transaction_id',v_payment.client_transaction_id,'amount',v_payment.amount,'currency',v_payment.currency);
end;
$$;
revoke all on function public.claim_license_reconciliation(uuid,uuid,uuid) from public,anon,authenticated;
grant execute on function public.claim_license_reconciliation(uuid,uuid,uuid) to service_role;
