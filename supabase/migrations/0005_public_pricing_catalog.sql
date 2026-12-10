-- Expose only merchant-safe pricing fields. Never expose internal commercial_config or routing defaults.
drop policy if exists "authenticated users can read active tiers" on public.tiers;
drop policy if exists "public can read active tiers" on public.tiers;
revoke select on public.tiers from anon, authenticated;

create or replace view public.public_catalog
with (security_barrier = true)
as
select
  t.code,
  t.name,
  t.description,
  t.reservation_price_eur as original_price_eur,
  coalesce(c.promotional_price_eur, t.reservation_price_eur) as current_price_eur,
  coalesce(c.discount_percent, 0) as discount_percent,
  c.campaign_identifier,
  c.name as campaign_name,
  c.starts_at,
  c.ends_at
from public.tiers t
left join lateral (
  select
    pc.promotional_price_eur,
    pc.discount_percent,
    pc.campaign_identifier,
    pc.name,
    pc.starts_at,
    pc.ends_at
  from public.pricing_campaigns pc
  where pc.tier_code = t.code
    and pc.is_active = true
    and (pc.starts_at is null or pc.starts_at <= now())
    and (pc.ends_at is null or pc.ends_at >= now())
  order by pc.starts_at desc nulls last, pc.created_at desc
  limit 1
) c on true
where t.is_active = true;

grant select on public.public_catalog to anon, authenticated;
