-- Initial commercial tiers. Confirm legal terms and commercial fee before enabling checkout.
alter table public.tiers
  add column if not exists commercial_config jsonb not null default '{}'::jsonb;

insert into public.tiers (code,name,reservation_price_eur,description,commercial_fee_rate,commercial_config,terms_version)
values
('D0_UNLIMITED','D0 Unlimited',500.00,'D0 settlement subject to approved provider capability, account eligibility and contractual terms.',0.120000,
 '{"settlement_target":"D0","daily_d0_limit":null,"limit_currency":"EUR","routing_default":"STRIPE_A"}'::jsonb,'draft-1'),
('D0_LIMITED','D0 Limited',200.00,'Up to the configured daily D0 limit; excess amount follows the approved deferred settlement schedule.',0.120000,
 '{"settlement_target":"D0_LIMITED","daily_d0_limit":200.00,"limit_currency":"EUR","excess_settlement_target":"D3","routing_default":"STRIPE_A_THEN_B"}'::jsonb,'draft-1'),
('D3_UNLIMITED','D3 Unlimited',60.00,'D3 settlement subject to approved provider capability, account eligibility and contractual terms.',0.120000,
 '{"settlement_target":"D3","daily_d0_limit":0,"limit_currency":"EUR","routing_default":"STRIPE_C_OR_A_B"}'::jsonb,'draft-1')
on conflict (code) do update set
  name=excluded.name,
  reservation_price_eur=excluded.reservation_price_eur,
  description=excluded.description,
  commercial_fee_rate=excluded.commercial_fee_rate,
  commercial_config=excluded.commercial_config,
  terms_version=excluded.terms_version;
