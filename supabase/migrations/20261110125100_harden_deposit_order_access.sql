ALTER TABLE public.deposits ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE public.deposits FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.deposits TO authenticated;
GRANT ALL ON TABLE public.deposits TO service_role;

DROP POLICY IF EXISTS "Users create own pending deposits" ON public.deposits;

DO $$
BEGIN
  IF to_regclass('public.deposit_orders') IS NOT NULL THEN
    EXECUTE 'ALTER TABLE public.deposit_orders ENABLE ROW LEVEL SECURITY';
    EXECUTE 'REVOKE ALL ON TABLE public.deposit_orders FROM PUBLIC, anon, authenticated';
  END IF;
END;
$$;

NOTIFY pgrst, 'reload schema';
