CREATE TABLE IF NOT EXISTS public.referrals (
  referee_id uuid PRIMARY KEY REFERENCES public.profiles(id) ON DELETE CASCADE,
  referrer_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  reward_amount numeric(12, 2) NOT NULL DEFAULT 50 CHECK (reward_amount = 50),
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'earned')),
  created_at timestamptz NOT NULL DEFAULT now(),
  earned_at timestamptz,
  CONSTRAINT referrals_no_self_referral CHECK (referrer_id <> referee_id)
);

CREATE INDEX IF NOT EXISTS referrals_referrer_created_at_idx
  ON public.referrals (referrer_id, created_at DESC);

ALTER TABLE public.referrals ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Users read their referrals" ON public.referrals;
CREATE POLICY "Users read their referrals"
  ON public.referrals FOR SELECT TO authenticated
  USING (referrer_id = auth.uid());

REVOKE ALL ON TABLE public.referrals FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.referrals TO authenticated;
GRANT ALL ON TABLE public.referrals TO service_role;

CREATE OR REPLACE FUNCTION public.get_my_referrals()
RETURNS TABLE (
  referee_unique_id text,
  referee_name text,
  referred_at timestamptz,
  reward_amount numeric,
  reward_status text,
  rewarded_at timestamptz
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT p.unique_id, p.name, r.created_at, r.reward_amount, r.status, r.earned_at
  FROM public.referrals AS r
  JOIN public.profiles AS p ON p.id = r.referee_id
  WHERE r.referrer_id = auth.uid()
  ORDER BY r.created_at DESC
$$;

REVOKE ALL ON FUNCTION public.get_my_referrals() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_my_referrals() TO authenticated;

CREATE OR REPLACE FUNCTION public.review_deposit(_id uuid, _approve boolean)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  d public.deposits%rowtype;
  is_first_approved_deposit boolean;
BEGIN
  IF NOT public.has_role(auth.uid(), 'admin') THEN
    RAISE EXCEPTION 'Forbidden';
  END IF;

  SELECT * INTO d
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
  ) INTO is_first_approved_deposit;

  UPDATE public.deposits
  SET status = CASE WHEN _approve THEN 'approved' ELSE 'rejected' END,
      reviewed_at = now(),
      extra_bonus = CASE
        WHEN _approve AND is_first_approved_deposit AND d.amount >= 500 THEN 200
        ELSE 0
      END
  WHERE id = _id;

  IF _approve AND is_first_approved_deposit THEN
    UPDATE public.referrals
    SET status = 'earned',
        earned_at = coalesce(earned_at, now())
    WHERE referee_id = d.user_id
      AND status = 'pending';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.review_deposit(uuid, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.review_deposit(uuid, boolean) TO authenticated;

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
  + coalesce((
    SELECT sum(reward_amount)
    FROM public.referrals
    WHERE referrer_id = auth.uid() AND status = 'earned'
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
