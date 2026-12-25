UPDATE public.referrals
SET reward_amount = 0
WHERE status = 'pending';

UPDATE public.platform_settings
SET referral_reward = 0
WHERE id = true;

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
        WHEN _approve AND d.amount >= 500 AND NOT EXISTS (
          SELECT 1
          FROM public.deposits AS prior
          WHERE prior.user_id = d.user_id
            AND prior.status = 'approved'
            AND prior.id <> d.id
        ) THEN 200
        ELSE 0
      END
  WHERE id = _id;

  IF _approve THEN
    -- Credit ₹50 on the first approved deposit; credit 1% on each later deposit.
    UPDATE public.referrals
    SET reward_amount = round(
          reward_amount
          + CASE
              WHEN is_first_approved_deposit THEN 50
              ELSE round(d.amount * 0.01, 2)
            END,
          2
        ),
        status = 'earned',
        earned_at = coalesce(earned_at, now())
    WHERE referee_id = d.user_id;
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.review_deposit(uuid, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.review_deposit(uuid, boolean) TO authenticated;

NOTIFY pgrst, 'reload schema';
