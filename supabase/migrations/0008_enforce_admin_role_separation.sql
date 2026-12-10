-- Enforce role separation for high-impact admin operations.
create or replace function public.has_mbway_admin_role(p_roles text[])
returns boolean language sql stable security definer set search_path = public, pg_temp
as $$ select exists(select 1 from public.admin_members a where a.user_id=auth.uid() and a.role=any(p_roles)); $$;
revoke all on function public.has_mbway_admin_role(text[]) from public, anon;
grant execute on function public.has_mbway_admin_role(text[]) to authenticated;

create or replace function public.admin_mark_reservation_paid(
  p_reservation_id uuid,p_received_amount numeric,p_received_currency text,p_method text,p_reason text
) returns jsonb language plpgsql security definer set search_path = public, pg_temp
as $$
declare v_r public.reservations%rowtype; v_actor uuid:=auth.uid();
begin
  if not public.has_mbway_admin_role(array['SUPER_ADMIN','FINANCE_ADMIN']) then raise exception 'FINANCE_ADMIN_REQUIRED' using errcode='42501'; end if;
  if p_received_amount is null or p_received_amount<=0 or length(trim(coalesce(p_reason,'')))<8 then raise exception 'AMOUNT_AND_REASON_REQUIRED' using errcode='22023'; end if;
  if p_method <> 'IBAN' then raise exception 'METHOD_REQUIRES_DEDICATED_VERIFICATION_FLOW' using errcode='22023'; end if;
  select * into v_r from public.reservations where id=p_reservation_id for update;
  if not found then raise exception 'RESERVATION_NOT_FOUND' using errcode='P0002'; end if;
  if v_r.status not in ('CREATED','AWAITING_PAYMENT','PENDING_CONFIRMATION') then raise exception 'RESERVATION_NOT_PAYABLE' using errcode='22023'; end if;
  if upper(coalesce(p_received_currency,'')) <> v_r.charge_currency::text or abs(p_received_amount-v_r.charge_amount)>0.01 then raise exception 'RECEIVED_AMOUNT_MISMATCH' using errcode='22023'; end if;
  update public.reservations set status='PAID',paid_at=now(),payment_method_requested='IBAN',payment_reviewed_by=v_actor,
    payment_reviewed_at=now(),payment_review_notes=left(p_reason,1000),provider_transaction_reference='MANUAL-VERIFIED-'||v_r.id::text,updated_at=now()
    where id=v_r.id;
  update public.merchants set status='PAID_PENDING_REVIEW',is_demo=true,updated_at=now() where id=v_r.merchant_id;
  insert into public.admin_audit_logs(actor_user_id,action,target_type,target_id,after_state,reason)
  values(v_actor,'RESERVATION_PAYMENT_VERIFIED','RESERVATION',v_r.id::text,
    jsonb_build_object('received_amount',p_received_amount,'received_currency',upper(p_received_currency),'method','IBAN'),left(p_reason,1000));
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
  if not public.has_mbway_admin_role(array['SUPER_ADMIN','OPERATIONS_ADMIN']) then raise exception 'OPERATIONS_ADMIN_REQUIRED' using errcode='42501'; end if;
  if length(trim(coalesce(p_reason,'')))<8 then raise exception 'REASON_REQUIRED' using errcode='22023'; end if;
  select * into v_merchant from public.merchants where id=p_merchant_id for update;
  if not found then raise exception 'MERCHANT_NOT_FOUND' using errcode='P0002'; end if;
  if v_merchant.status<>'PAID_PENDING_REVIEW' or not exists(select 1 from public.reservations r where r.merchant_id=v_merchant.id and r.status='PAID') then raise exception 'PAYMENT_AND_REVIEW_REQUIRED' using errcode='42501'; end if;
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
