-- Prevent manual admin confirmation from bypassing the PIX verification path or accepting mismatched amounts.
create or replace function public.admin_mark_reservation_paid(
  p_reservation_id uuid,p_received_amount numeric,p_received_currency text,p_method text,p_reason text
) returns jsonb language plpgsql security definer set search_path = public, pg_temp
as $$
declare v_r public.reservations%rowtype; v_actor uuid:=auth.uid();
begin
  if not public.is_mbway_admin() then raise exception 'ADMIN_REQUIRED' using errcode='42501'; end if;
  if p_received_amount is null or p_received_amount<=0 or length(trim(coalesce(p_reason,'')))<8 then
    raise exception 'AMOUNT_AND_REASON_REQUIRED' using errcode='22023';
  end if;
  if p_method <> 'IBAN' then raise exception 'METHOD_REQUIRES_DEDICATED_VERIFICATION_FLOW' using errcode='22023'; end if;
  select * into v_r from public.reservations where id=p_reservation_id for update;
  if not found then raise exception 'RESERVATION_NOT_FOUND' using errcode='P0002'; end if;
  if v_r.status not in ('CREATED','AWAITING_PAYMENT','PENDING_CONFIRMATION') then raise exception 'RESERVATION_NOT_PAYABLE' using errcode='22023'; end if;
  if upper(coalesce(p_received_currency,'')) <> v_r.charge_currency::text
    or abs(p_received_amount-v_r.charge_amount)>0.01 then
    raise exception 'RECEIVED_AMOUNT_MISMATCH' using errcode='22023';
  end if;
  update public.reservations set status='PAID',paid_at=now(),payment_method_requested='IBAN',payment_reviewed_by=v_actor,
    payment_reviewed_at=now(),payment_review_notes=left(p_reason,1000),
    provider_transaction_reference='MANUAL-VERIFIED-'||v_r.id::text,updated_at=now() where id=v_r.id;
  update public.merchants set status='PAID_PENDING_REVIEW',is_demo=true,updated_at=now() where id=v_r.merchant_id;
  insert into public.admin_audit_logs(actor_user_id,action,target_type,target_id,after_state,reason)
  values(v_actor,'RESERVATION_PAYMENT_VERIFIED','RESERVATION',v_r.id::text,
    jsonb_build_object('received_amount',p_received_amount,'received_currency',upper(p_received_currency),'method','IBAN'),left(p_reason,1000));
  return jsonb_build_object('reservation_id',v_r.id,'status','PAID','merchant_status','PAID_PENDING_REVIEW');
end;
$$;
revoke all on function public.admin_mark_reservation_paid(uuid,numeric,text,text,text) from public, anon;
grant execute on function public.admin_mark_reservation_paid(uuid,numeric,text,text,text) to authenticated;
