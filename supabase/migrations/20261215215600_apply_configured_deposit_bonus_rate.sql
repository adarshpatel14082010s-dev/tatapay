DO $$
BEGIN
  IF EXISTS (
    SELECT 1
    FROM pg_attribute
    WHERE attrelid = 'public.deposits'::regclass
      AND attname = 'bonus'
      AND attgenerated <> ''
      AND NOT attisdropped
  ) THEN
    ALTER TABLE public.deposits
      ALTER COLUMN bonus DROP EXPRESSION;
  END IF;
END;
$$;

ALTER TABLE public.deposits
  ADD COLUMN IF NOT EXISTS bonus_rate_snapshot numeric;

CREATE OR REPLACE FUNCTION public.snapshot_deposit_bonus_rate()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  current_bonus_rate numeric;
BEGIN
  IF NEW.payment_method NOT IN ('upi', 'usdt') THEN
    RETURN NEW;
  END IF;

  SELECT u.bonus_rate
  INTO current_bonus_rate
  FROM public.usdt_deposit_settings AS u
  WHERE u.id = true;
  IF NOT FOUND OR current_bonus_rate IS NULL THEN
    RAISE EXCEPTION 'Deposit bonus settings are unavailable.';
  END IF;

  NEW.bonus_rate_snapshot := current_bonus_rate;
  NEW.bonus := round(NEW.amount * current_bonus_rate, 2);
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS deposits_snapshot_bonus_rate ON public.deposits;
CREATE TRIGGER deposits_snapshot_bonus_rate
  BEFORE INSERT ON public.deposits
  FOR EACH ROW
  EXECUTE FUNCTION public.snapshot_deposit_bonus_rate();

DROP FUNCTION IF EXISTS public.create_usdt_order(numeric, text);

CREATE FUNCTION public.create_usdt_order(_amount numeric, _network text)
RETURNS TABLE (
  order_no text,
  order_amount text,
  inr_value text,
  order_network text,
  order_address text,
  order_created_at timestamptz,
  order_expires_at timestamptz,
  bonus_rate text,
  bonus_inr text
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  uid uuid := auth.uid();
  order_number text;
  inr_amount numeric;
  minimum_amount numeric;
  maximum_amount numeric;
  exchange_rate numeric;
  deposit_bonus_rate numeric;
  bonus_amount numeric;
  receiving_address text;
  new_expires_at timestamptz;
BEGIN
  IF uid IS NULL THEN
    RAISE EXCEPTION 'Sign in to continue.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.platform_settings WHERE id = true AND usdt_deposits_enabled
  ) THEN
    RAISE EXCEPTION 'USDT deposits are temporarily unavailable.';
  END IF;

  SELECT u.min_usdt_deposit, u.max_usdt_deposit, u.inr_per_usdt, u.bonus_rate
  INTO minimum_amount, maximum_amount, exchange_rate, deposit_bonus_rate
  FROM public.usdt_deposit_settings AS u
  WHERE u.id = true;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'USDT deposit settings are unavailable.';
  END IF;
  IF _amount IS NULL OR _amount::text IN ('NaN', 'Infinity', '-Infinity')
     OR _amount < minimum_amount OR _amount > maximum_amount THEN
    RAISE EXCEPTION 'Enter a USDT amount between % and %.', minimum_amount, maximum_amount;
  END IF;
  IF _network IS NULL OR _network NOT IN ('trc20', 'bsc20') THEN
    RAISE EXCEPTION 'Select a valid chain type.';
  END IF;

  SELECT CASE _network
    WHEN 'trc20' THEN s.usdt_trc20_address
    WHEN 'bsc20' THEN s.usdt_bsc20_address
  END
  INTO receiving_address
  FROM public.platform_settings AS s
  WHERE s.id = true;
  IF coalesce(receiving_address, '') = '' THEN
    RAISE EXCEPTION 'The receiving address for this network is not configured.';
  END IF;
  IF _amount <= 0 THEN
    RAISE EXCEPTION 'Enter a positive USDT amount.';
  END IF;

  order_number := 'U' || to_char(now() AT TIME ZONE 'UTC', 'YYYYMMDDHH24MISS')
    || lpad(floor(random() * 1000000)::text, 6, '0');
  inr_amount := round(_amount * exchange_rate, 2);
  bonus_amount := round(inr_amount * deposit_bonus_rate, 2);
  new_expires_at := now() + interval '15 minutes';

  INSERT INTO public.deposits (
    user_id, amount, bonus, bonus_rate_snapshot, status, utr, proof_path,
    payment_method, network, receiver_address, expires_at
  )
  VALUES (
    uid, inr_amount, bonus_amount, deposit_bonus_rate, 'pending', order_number, '',
    'usdt', _network, receiving_address, new_expires_at
  );

  RETURN QUERY SELECT
    order_number,
    _amount::text,
    inr_amount::text,
    _network,
    receiving_address,
    now(),
    new_expires_at,
    deposit_bonus_rate::text,
    bonus_amount::text;
END;
$$;

REVOKE ALL ON FUNCTION public.create_usdt_order(numeric, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_usdt_order(numeric, text) TO authenticated;

CREATE OR REPLACE FUNCTION public.review_deposit(_id uuid, _approve boolean)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  d public.deposits%rowtype;
  is_first_approved_deposit boolean;
  first_minimum numeric;
  first_bonus numeric;
  deposit_bonus_rate numeric;
  applied_bonus_rate numeric;
BEGIN
  IF NOT public.has_role(auth.uid(), 'admin') THEN
    RAISE EXCEPTION 'Forbidden';
  END IF;

  SELECT *
  INTO d
  FROM public.deposits
  WHERE id = _id AND status = 'pending'
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Request not found or already reviewed.';
  END IF;
  IF coalesce(d.proof_path, '') = '' THEN
    RAISE EXCEPTION 'Payment proof has not been submitted.';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtext(d.user_id::text));
  SELECT NOT EXISTS (
    SELECT 1
    FROM public.deposits AS prior
    WHERE prior.user_id = d.user_id
      AND prior.status = 'approved'
      AND prior.id <> d.id
  )
  INTO is_first_approved_deposit;

  SELECT s.first_deposit_minimum, s.first_deposit_bonus
  INTO first_minimum, first_bonus
  FROM public.platform_settings AS s
  WHERE s.id = true;
  SELECT u.bonus_rate
  INTO deposit_bonus_rate
  FROM public.usdt_deposit_settings AS u
  WHERE u.id = true;
  IF deposit_bonus_rate IS NULL THEN
    RAISE EXCEPTION 'Deposit bonus settings are unavailable.';
  END IF;
  applied_bonus_rate := coalesce(d.bonus_rate_snapshot, deposit_bonus_rate);

  UPDATE public.deposits
  SET status = CASE WHEN _approve THEN 'approved' ELSE 'rejected' END,
      reviewed_at = now(),
      bonus = CASE WHEN _approve THEN round(d.amount * applied_bonus_rate, 2) ELSE 0 END,
      extra_bonus = CASE
        WHEN _approve AND is_first_approved_deposit
          AND d.amount >= first_minimum
        THEN first_bonus
        ELSE 0
      END
  WHERE id = _id;

  IF _approve THEN
    UPDATE public.referrals AS r
    SET reward_amount = round(
          coalesce(r.reward_amount, 0)
          + CASE
              WHEN is_first_approved_deposit THEN 50
              ELSE round(d.amount * 0.01, 2)
            END,
          2
        ),
        status = 'earned',
        earned_at = coalesce(r.earned_at, now())
    WHERE r.referee_id = d.user_id;
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.review_deposit(uuid, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.review_deposit(uuid, boolean) TO authenticated;

NOTIFY pgrst, 'reload schema';
