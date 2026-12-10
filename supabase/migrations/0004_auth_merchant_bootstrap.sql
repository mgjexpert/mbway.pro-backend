-- Create a DEMO merchant and OWNER membership for every newly registered Supabase Auth user.
-- This runs inside the auth.users transaction; no service-role key is required by the application.
create or replace function public.handle_new_auth_user()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  new_merchant_id uuid;
  countries text[] := '{}';
begin
  if jsonb_typeof(new.raw_user_meta_data->'operating_countries') = 'array' then
    select coalesce(array_agg(value), '{}')
      into countries
      from jsonb_array_elements_text(new.raw_user_meta_data->'operating_countries') as item(value);
  end if;

  insert into public.merchants (
    display_name,
    company_name,
    email,
    phone,
    whatsapp,
    telegram,
    business_type,
    monthly_volume_band,
    operating_countries,
    status,
    is_demo
  )
  values (
    coalesce(nullif(trim(new.raw_user_meta_data->>'display_name'), ''), nullif(split_part(coalesce(new.email, ''), '@', 1), ''), 'Merchant'),
    nullif(trim(new.raw_user_meta_data->>'company_name'), ''),
    coalesce(new.email, ''),
    nullif(trim(new.raw_user_meta_data->>'phone'), ''),
    nullif(trim(new.raw_user_meta_data->>'whatsapp'), ''),
    nullif(trim(new.raw_user_meta_data->>'telegram'), ''),
    nullif(trim(new.raw_user_meta_data->>'business_type'), ''),
    nullif(trim(new.raw_user_meta_data->>'monthly_volume_band'), ''),
    countries,
    'DEMO',
    true
  )
  returning id into new_merchant_id;

  insert into public.merchant_members (merchant_id, user_id, role)
  values (new_merchant_id, new.id, 'OWNER');

  return new;
end;
$$;

drop trigger if exists on_auth_user_created_mbway on auth.users;
create trigger on_auth_user_created_mbway
  after insert on auth.users
  for each row execute procedure public.handle_new_auth_user();

-- Public pricing is safe to expose; internal provider and merchant data remain protected by RLS.
drop policy if exists "public can read active tiers" on public.tiers;
create policy "public can read active tiers"
  on public.tiers for select to anon, authenticated
  using (is_active = true);
