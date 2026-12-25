CREATE TABLE public.newbie_deposit_bonus_claims (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL UNIQUE REFERENCES public.profiles(id) ON DELETE CASCADE,
  approved_deposit_total numeric(12, 2) NOT NULL CHECK (approved_deposit_total >= 50000),
  bonus_amount numeric(12, 2) NOT NULL CHECK (bonus_amount = 1000),
  wallet_credit_id uuid NOT NULL UNIQUE REFERENCES public.wallet_credits(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.newbie_deposit_bonus_claims ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.newbie_deposit_bonus_claims FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.newbie_deposit_bonus_claims TO authenticated;

CREATE POLICY "Users can read their newbie deposit bonus claim"
  ON public.newbie_deposit_bonus_claims
  FOR SELECT
  TO authenticated
  USING (user_id = auth.uid());

CREATE OR REPLACE FUNCTION public.claim_newbie_deposit_bonus()
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  claimant_id uuid := auth.uid();
  approved_total numeric(12, 2);
  credit_id uuid;
BEGIN
  IF claimant_id IS NULL THEN
    RAISE EXCEPTION 'Sign in to claim the newbie deposit bonus.';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtext(claimant_id::text));

  SELECT c.wallet_credit_id
  INTO credit_id
  FROM public.newbie_deposit_bonus_claims AS c
  WHERE c.user_id = claimant_id;
  IF FOUND THEN
    RETURN credit_id;
  END IF;

  SELECT round(coalesce(sum(d.amount), 0), 2)
  INTO approved_total
  FROM public.deposits AS d
  WHERE d.user_id = claimant_id
    AND d.status = 'approved';

  IF approved_total < 50000 THEN
    RAISE EXCEPTION 'Your approved deposits have not reached ₹50,000 yet.';
  END IF;

  INSERT INTO public.wallet_credits (request_id, user_id, amount, reason, created_by)
  VALUES (
    gen_random_uuid(),
    claimant_id,
    1000,
    format(
      'Newbie deposit task bonus (approved deposits: ₹%s)',
      to_char(approved_total, 'FM9999999990.00')
    ),
    claimant_id
  )
  RETURNING id INTO credit_id;

  INSERT INTO public.newbie_deposit_bonus_claims (
    user_id,
    approved_deposit_total,
    bonus_amount,
    wallet_credit_id
  )
  VALUES (claimant_id, approved_total, 1000, credit_id);

  RETURN credit_id;
END;
$$;

REVOKE ALL ON FUNCTION public.claim_newbie_deposit_bonus() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.claim_newbie_deposit_bonus() TO authenticated;

CREATE OR REPLACE FUNCTION public.claim_daily_deposit_bonus(_deposit_day date)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  claimant_id uuid := auth.uid();
  day_start timestamptz;
  day_end timestamptz;
  approved_total numeric(12, 2);
  bonus_amount numeric(12, 2);
  threshold_amount numeric(12, 2);
  credit_id uuid;
BEGIN
  IF claimant_id IS NULL THEN
    RAISE EXCEPTION 'Sign in to claim a daily deposit bonus.';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtext(claimant_id::text));

  SELECT c.wallet_credit_id
  INTO credit_id
  FROM public.daily_deposit_bonus_claims AS c
  WHERE c.user_id = claimant_id AND c.deposit_day = _deposit_day;
  IF FOUND THEN
    RETURN credit_id;
  END IF;

  IF _deposit_day IS NULL
    OR _deposit_day <> ((now() AT TIME ZONE 'Asia/Kolkata')::date - 1) THEN
    RAISE EXCEPTION 'Only yesterday''s daily deposit bonus can be claimed.';
  END IF;

  day_start := _deposit_day::timestamp AT TIME ZONE 'Asia/Kolkata';
  day_end := (_deposit_day + 1)::timestamp AT TIME ZONE 'Asia/Kolkata';

  SELECT round(coalesce(sum(d.amount), 0), 2)
  INTO approved_total
  FROM public.deposits AS d
  WHERE d.user_id = claimant_id
    AND d.status = 'approved'
    AND d.reviewed_at >= day_start
    AND d.reviewed_at < day_end;

  SELECT t.threshold_amount, t.bonus_amount
  INTO threshold_amount, bonus_amount
  FROM public.daily_deposit_bonus_tiers AS t
  WHERE approved_total >= t.threshold_amount
  ORDER BY t.threshold_amount DESC
  LIMIT 1;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Your approved deposits for that day did not reach the minimum bonus tier.';
  END IF;

  INSERT INTO public.wallet_credits (request_id, user_id, amount, reason, created_by)
  VALUES (
    gen_random_uuid(),
    claimant_id,
    bonus_amount,
    format(
      'Daily deposit bonus for %s (approved deposits: ₹%s)',
      _deposit_day,
      to_char(approved_total, 'FM9999999990.00')
    ),
    claimant_id
  )
  RETURNING id INTO credit_id;

  INSERT INTO public.daily_deposit_bonus_claims (
    user_id,
    deposit_day,
    approved_deposit_total,
    threshold_amount,
    bonus_amount,
    wallet_credit_id
  )
  VALUES (
    claimant_id,
    _deposit_day,
    approved_total,
    threshold_amount,
    bonus_amount,
    credit_id
  );

  RETURN credit_id;
END;
$$;

REVOKE ALL ON FUNCTION public.claim_daily_deposit_bonus(date) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.claim_daily_deposit_bonus(date) TO authenticated;

NOTIFY pgrst, 'reload schema';
