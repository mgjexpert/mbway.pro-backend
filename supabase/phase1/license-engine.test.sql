\set ON_ERROR_STOP on
-- Disposable database only. Minimal dependencies for the existing billing migrations.
create role anon nologin;
create role authenticated nologin;
create role service_role nologin bypassrls;
create schema auth;
create table auth.users(id uuid primary key);
create type public.merchant_status as enum ('PENDING_ONBOARDING','DEMO','ACTIVE','SUSPENDED','REJECTED');
create table public.merchants(id uuid primary key,status public.merchant_status default 'DEMO',is_demo boolean default true,tier_code text,updated_at timestamptz default now());
create table public.merchant_members(merchant_id uuid references public.merchants,user_id uuid references auth.users,role text,primary key(merchant_id,user_id));
create table public.tiers(code text primary key,name text not null,terms_version text,commercial_config jsonb default '{}'::jsonb,price numeric(14,2),is_active boolean default true);
create view public.public_catalog as select code,name,price as original_price_eur,price as current_price_eur from public.tiers where is_active;
create table public.provider_connections(id uuid primary key,connection_status text);
create table public.admin_audit_logs(actor_user_id uuid,action text not null,target_type text not null,target_id text,after_state jsonb,reason text);
\ir ../migrations/0011_platform_billing_perpetual_licenses.sql
\ir ../migrations/0012_merchant_api_keys.sql
\ir license-engine.candidate.sql
grant usage on schema public,auth to service_role;
grant all on all tables in schema public,auth to service_role;
insert into auth.users values ('10000000-0000-4000-8000-000000000001'),('10000000-0000-4000-8000-000000000002');
insert into public.merchants(id) values ('20000000-0000-4000-8000-000000000001'),('20000000-0000-4000-8000-000000000002');
insert into public.merchant_members values
 ('20000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001','OWNER'),
 ('20000000-0000-4000-8000-000000000002','10000000-0000-4000-8000-000000000002','OWNER');
insert into public.tiers(code,name,price) values ('SIBS_D0_LIMITED','A',100),('SIBS_D0_UNLIMITED','B',250);
do $$
begin
  if has_function_privilege('authenticated','public.confirm_platform_payment(uuid,text,numeric,text,jsonb)','EXECUTE')
     or has_function_privilege('anon','public.rotate_license_api_key(uuid,uuid,uuid,text,text,text)','EXECUTE')
     or has_function_privilege('authenticated','public.create_license_checkout(uuid,uuid,uuid,jsonb,numeric,text)','EXECUTE') then
    raise exception 'Unexpected client RPC privilege';
  end if;
end $$;

set role service_role;
do $$
declare
  v_order uuid := '30000000-0000-4000-8000-000000000001';
  v_user uuid := '10000000-0000-4000-8000-000000000001';
  v_other uuid := '10000000-0000-4000-8000-000000000002';
  v_merchant uuid := '20000000-0000-4000-8000-000000000001';
  v_foreign uuid := '20000000-0000-4000-8000-000000000002';
  v_cart jsonb := '[{"tier_code":"SIBS_D0_LIMITED","quantity":2},{"tier_code":"SIBS_D0_UNLIMITED","quantity":1}]';
  v_checkout jsonb;
  v_replay jsonb;
  v_paid jsonb;
  v_payment uuid;
  v_license uuid;
  v_other_license uuid;
begin
  v_checkout:=public.create_license_checkout(v_order,v_user,v_merchant,v_cart,6,repeat('a',64));
  if (v_checkout->>'created')::boolean is not true or (v_checkout->>'amount_brl')::numeric<>2700 then raise exception 'Incorrect checkout total'; end if;
  v_payment:=(v_checkout->>'payment_id')::uuid;
  if public.claim_license_reconciliation(v_order,v_other,v_foreign) is not null then raise exception 'Cross-tenant reconciliation'; end if;
  if public.claim_license_reconciliation(v_order,v_user,v_merchant) is null then raise exception 'Initial reconciliation unavailable'; end if;
  if public.claim_license_reconciliation(v_order,v_user,v_merchant) is not null then raise exception 'Reconciliation throttle failed'; end if;
  v_replay:=public.create_license_checkout(v_order,v_user,v_merchant,v_cart,7,repeat('b',64));
  if (v_replay->>'created')::boolean is not false or (v_replay->>'payment_id')::uuid<>v_payment or (v_replay->>'amount_brl')::numeric<>2700 then raise exception 'Incorrect replay'; end if;
  begin
    perform public.create_license_checkout(v_order,v_user,v_merchant,'[{"tier_code":"SIBS_D0_LIMITED","quantity":1}]',6,repeat('a',64));
    raise exception 'Changed cart accepted';
  exception when sqlstate '22023' then null; end;
  begin
    perform public.create_license_checkout(v_order,v_other,v_foreign,v_cart,6,repeat('a',64));
    raise exception 'Cross-tenant checkout accepted';
  exception when insufficient_privilege then null; end;
  begin
    perform public.confirm_platform_payment(v_payment,'provider-test',2699.99,'BRL');
    raise exception 'Wrong payment amount accepted';
  exception when sqlstate '22023' then null; end;
  begin
    perform public.confirm_platform_payment(v_payment,'provider-test',2700,'EUR');
    raise exception 'Wrong payment currency accepted';
  exception when sqlstate '22023' then null; end;
  if exists(select 1 from public.licenses) then raise exception 'Provisioned before confirmation'; end if;
  update public.merchants set status='SUSPENDED' where id=v_merchant;
  v_paid:=public.confirm_platform_payment(v_payment,'provider-test',2700,'BRL');
  if (select status from public.merchants where id=v_merchant)<>'SUSPENDED' then raise exception 'Payment bypassed merchant restriction'; end if;
  update public.merchants set status='ACTIVE' where id=v_merchant;
  if jsonb_array_length(v_paid->'license_ids')<>3 then raise exception 'Expected three licenses'; end if;
  if (select count(distinct account_reference) from public.licenses where order_id=v_order)<>3 then raise exception 'Account references not unique'; end if;
  if (select count(*) from public.licenses where order_id=v_order and tier_code='SIBS_D0_LIMITED')<>2 then raise exception 'Incorrect quantity expansion'; end if;
  v_replay:=public.confirm_platform_payment(v_payment,'provider-test',2700,'BRL');
  if v_replay->>'status'<>'already_confirmed' or (select count(*) from public.licenses)<>3 then raise exception 'Confirmation replay created licenses'; end if;
  if exists(select 1 from public.merchant_entitlements where processing_enabled) or exists(select 1 from public.merchants where processing_enabled) then raise exception 'Processing enabled prematurely'; end if;
  select id into v_license from public.licenses order by id limit 1;
  select id into v_other_license from public.licenses where id<>v_license order by id limit 1;
  begin
    perform public.rotate_license_api_key(v_license,v_foreign,v_other,repeat('c',64),'mbp_live_example','Foreign key');
    raise exception 'Cross-tenant key accepted';
  exception when insufficient_privilege then null; end;
  perform public.rotate_license_api_key(v_license,v_merchant,v_user,repeat('c',64),'mbp_live_example','First key');
  perform public.rotate_license_api_key(v_other_license,v_merchant,v_user,repeat('d',64),'mbp_live_example','Other license');
  perform public.rotate_license_api_key(v_license,v_merchant,v_user,repeat('e',64),'mbp_live_example','Rotated key');
  if (select count(*) from public.merchant_api_keys where license_id=v_license and status='ACTIVE')<>1
    or (select count(*) from public.merchant_api_keys where license_id=v_license and status='REVOKED')<>1
    or (select count(*) from public.merchant_api_keys where license_id=v_other_license and status='ACTIVE')<>1 then raise exception 'Rotation broke isolation'; end if;
  raise notice 'PASS: checkout totals, replay, tenant isolation, invalid amounts/currency, quantity expansion, API key rotation';
end $$;
reset role;
