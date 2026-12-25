CREATE OR REPLACE FUNCTION public.request_withdrawal(
  _amount numeric,
  _method text,
  _account text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  bal numeric;
  nid uuid;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Not signed in';
  END IF;
  IF _amount IS NULL OR _amount::text IN ('NaN', 'Infinity', '-Infinity') OR _amount <= 0 THEN
    RAISE EXCEPTION 'Invalid amount';
  END IF;
  IF _amount < 100 THEN
    RAISE EXCEPTION 'Minimum withdrawal amount is 100.';
  END IF;
  IF length(trim(coalesce(_account, ''))) < 3 OR length(_account) > 100 THEN
    RAISE EXCEPTION 'Invalid account';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtext(auth.uid()::text));
  SELECT coalesce((
    SELECT sum(amount + coalesce(bonus, 0) + extra_bonus)
    FROM public.deposits
    WHERE user_id = auth.uid() AND status = 'approved'
  ), 0)
  + coalesce((
    SELECT signup_bonus FROM public.profiles WHERE id = auth.uid()
  ), 0)
  - coalesce((
    SELECT sum(amount) FROM public.withdrawals
    WHERE user_id = auth.uid() AND status <> 'rejected'
  ), 0)
  INTO bal;

  IF _amount > bal THEN
    RAISE EXCEPTION 'Insufficient balance';
  END IF;
  INSERT INTO public.withdrawals (user_id, amount, method, account)
  VALUES (auth.uid(), _amount, left(_method, 30), trim(_account))
  RETURNING id INTO nid;
  RETURN nid;
END;
$$;

REVOKE ALL ON FUNCTION public.request_withdrawal(numeric, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.request_withdrawal(numeric, text, text) TO authenticated;

NOTIFY pgrst, 'reload schema';
