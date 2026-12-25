CREATE OR REPLACE FUNCTION public.admin_get_today_approved_deposit_total()
RETURNS numeric
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  admin_id uuid := auth.uid();
  day_start timestamptz := date_trunc(
    'day',
    now() AT TIME ZONE 'Asia/Kolkata'
  ) AT TIME ZONE 'Asia/Kolkata';
  day_end timestamptz;
  deposit_total numeric;
BEGIN
  IF admin_id IS NULL OR NOT public.has_role(admin_id, 'admin') THEN
    RAISE EXCEPTION 'Admin access required.';
  END IF;

  day_end := day_start + interval '1 day';
  SELECT coalesce(sum(d.amount), 0)
  INTO deposit_total
  FROM public.deposits AS d
  WHERE d.status = 'approved'
    AND d.reviewed_at >= day_start
    AND d.reviewed_at < day_end;

  RETURN round(deposit_total, 2);
END;
$$;

REVOKE ALL ON FUNCTION public.admin_get_today_approved_deposit_total() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_get_today_approved_deposit_total() TO authenticated;
