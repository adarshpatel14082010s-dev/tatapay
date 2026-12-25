CREATE OR REPLACE FUNCTION public.enforce_unpaid_inr_order_limit()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  unpaid_order_count integer;
  last_unpaid_order_created_at timestamptz;
BEGIN
  IF NEW.payment_method <> 'upi' OR NEW.order_no IS NULL THEN
    RETURN NEW;
  END IF;

  PERFORM pg_advisory_xact_lock(hashtext(NEW.user_id::text));

  SELECT count(*), max(recent.created_at)
  INTO unpaid_order_count, last_unpaid_order_created_at
  FROM (
    SELECT d.created_at
    FROM public.deposits AS d
    WHERE d.user_id = NEW.user_id
      AND d.payment_method = 'upi'
      AND d.order_no IS NOT NULL
      AND coalesce(d.proof_path, '') = ''
      AND (
        d.status IN ('expired', 'cancelled')
        OR (d.status = 'pending' AND d.expires_at <= now())
      )
    ORDER BY d.created_at DESC, d.id DESC
    LIMIT 6
  ) AS recent;

  IF unpaid_order_count >= 6
     AND last_unpaid_order_created_at + interval '24 hours' > now() THEN
    RAISE EXCEPTION 'Too many unpaid INR deposit orders. Try again after 24 hours.';
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.enforce_unpaid_inr_order_limit() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER enforce_unpaid_inr_order_limit_before_insert
BEFORE INSERT ON public.deposits
FOR EACH ROW
EXECUTE FUNCTION public.enforce_unpaid_inr_order_limit();
