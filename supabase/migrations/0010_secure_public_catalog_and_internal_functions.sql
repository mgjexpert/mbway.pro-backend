-- Make the public pricing view respect base-table RLS.
ALTER VIEW public.public_catalog SET (security_invoker = true);

GRANT SELECT ON TABLE public.tiers TO anon, authenticated;
GRANT SELECT ON TABLE public.pricing_campaigns TO anon, authenticated;

DROP POLICY IF EXISTS "public can read active tiers" ON public.tiers;
CREATE POLICY "public can read active tiers"
  ON public.tiers
  FOR SELECT
  TO anon, authenticated
  USING (is_active = true);

DROP POLICY IF EXISTS "anon can read active pricing campaigns" ON public.pricing_campaigns;
CREATE POLICY "anon can read active pricing campaigns"
  ON public.pricing_campaigns
  FOR SELECT
  TO anon
  USING (
    is_active = true
    AND (starts_at IS NULL OR starts_at <= now())
    AND (ends_at IS NULL OR ends_at > now())
  );

-- These routines are only invoked by database triggers or trusted functions.
REVOKE EXECUTE ON FUNCTION public.handle_new_auth_user() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.rls_auto_enable() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.has_mbway_admin_role(text[]) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.is_mbway_admin() FROM PUBLIC, anon, authenticated;
