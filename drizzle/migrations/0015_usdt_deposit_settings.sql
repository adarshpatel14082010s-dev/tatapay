ALTER TABLE public.deposits
  DROP CONSTRAINT IF EXISTS deposits_amount_check;

ALTER TABLE public.deposits
  ADD CONSTRAINT deposits_amount_check
  CHECK (
    (payment_method = 'usdt' AND amount >= 100)
    OR (payment_method <> 'usdt' AND amount BETWEEN 100 AND 10000)
  );

DROP POLICY IF EXISTS "Users create own pending deposits" ON public.deposits;
CREATE POLICY "Users create own pending deposits"
  ON public.deposits
  FOR INSERT
  TO authenticated
  WITH CHECK (
    auth.uid() = user_id
    AND status = 'pending'
    AND reviewed_at IS NULL
    AND payment_method <> 'usdt'
    AND amount BETWEEN 300 AND 10000
  );

CREATE TABLE IF NOT EXISTS public.usdt_deposit_settings (
  id boolean PRIMARY KEY DEFAULT true CHECK (id),
  min_usdt_deposit numeric NOT NULL CHECK (min_usdt_deposit > 0 AND min_usdt_deposit = trunc(min_usdt_deposit)),
  max_usdt_deposit numeric NOT NULL CHECK (max_usdt_deposit >= min_usdt_deposit AND max_usdt_deposit = trunc(max_usdt_deposit)),
  inr_per_usdt numeric NOT NULL CHECK (inr_per_usdt > 0),
  bonus_rate numeric NOT NULL CHECK (bonus_rate >= 0 AND bonus_rate < 1)
);

INSERT INTO public.usdt_deposit_settings (id, min_usdt_deposit, max_usdt_deposit, inr_per_usdt, bonus_rate)
VALUES (true, 100, 100000, 115, 0.042)
ON CONFLICT (id) DO UPDATE
SET min_usdt_deposit = EXCLUDED.min_usdt_deposit,
    max_usdt_deposit = EXCLUDED.max_usdt_deposit,
    inr_per_usdt = EXCLUDED.inr_per_usdt,
    bonus_rate = EXCLUDED.bonus_rate;

REVOKE ALL ON TABLE public.usdt_deposit_settings FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.get_usdt_deposit_settings()
RETURNS TABLE (min_usdt_deposit text, max_usdt_deposit text, inr_per_usdt text, bonus_rate text)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT s.min_usdt_deposit::text, s.max_usdt_deposit::text, s.inr_per_usdt::text, s.bonus_rate::text
  FROM public.usdt_deposit_settings AS s
  WHERE s.id = true
$$;

REVOKE ALL ON FUNCTION public.get_usdt_deposit_settings() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_usdt_deposit_settings() TO anon, authenticated;

DROP FUNCTION IF EXISTS public.create_usdt_order(numeric, text);

CREATE FUNCTION public.create_usdt_order(_amount numeric, _network text)
RETURNS TABLE (order_no text, order_amount text, inr_value text, order_network text, order_created_at timestamptz)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  _user uuid := auth.uid();
  _no text;
  _inr numeric;
  _minimum numeric;
  _maximum numeric;
  _rate numeric;
BEGIN
  IF _user IS NULL THEN
    RAISE EXCEPTION 'Sign in to continue.';
  END IF;

  SELECT s.min_usdt_deposit, s.max_usdt_deposit, s.inr_per_usdt
  INTO _minimum, _maximum, _rate
  FROM public.usdt_deposit_settings AS s
  WHERE s.id = true;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'USDT deposit settings are unavailable.';
  END IF;

  IF _amount IS NULL
     OR _amount::text IN ('NaN', 'Infinity', '-Infinity')
     OR _amount <= 0
     OR _amount < _minimum
     OR _amount > _maximum THEN
    RAISE EXCEPTION 'Enter a USDT amount between % and % (about ₹% to ₹%).',
      to_char(_minimum, 'FM999,999,999,990'),
      to_char(_maximum, 'FM999,999,999,990'),
      to_char(round(_minimum * _rate, 2), 'FM999,999,999,990.00'),
      to_char(round(_maximum * _rate, 2), 'FM999,999,999,990.00');
  END IF;

  IF _network IS NULL OR _network NOT IN ('trc20', 'bsc20') THEN
    RAISE EXCEPTION 'Select a valid chain type.';
  END IF;

  _no := 'U' || to_char(now() AT TIME ZONE 'UTC', 'YYYYMMDDHH24MISS') || lpad(floor(random() * 1000000)::text, 6, '0');
  _inr := round(_amount * _rate, 2);

  INSERT INTO public.deposits (user_id, amount, status, utr, proof_path, payment_method, network)
  VALUES (_user, _inr, 'pending', _no, '', 'usdt', _network);

  RETURN QUERY SELECT _no, _amount::text, _inr::text, _network, now();
END $$;

REVOKE ALL ON FUNCTION public.create_usdt_order(numeric, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.create_usdt_order(numeric, text) FROM anon;
GRANT EXECUTE ON FUNCTION public.create_usdt_order(numeric, text) TO authenticated;

NOTIFY pgrst, 'reload schema';
