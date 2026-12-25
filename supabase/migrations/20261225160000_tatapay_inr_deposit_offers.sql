BEGIN;

ALTER TABLE public.platform_settings
  ADD COLUMN IF NOT EXISTS inr_bonus_rate numeric NOT NULL DEFAULT 0.06,
  ADD COLUMN IF NOT EXISTS first_deposit_bonus_tiers jsonb NOT NULL DEFAULT '[]'::jsonb,
  ADD COLUMN IF NOT EXISTS second_deposit_bonus_tiers jsonb NOT NULL DEFAULT '[]'::jsonb;

ALTER TABLE public.platform_settings
  ALTER COLUMN inr_bonus_rate SET DEFAULT 0.06,
  ALTER COLUMN first_deposit_bonus_tiers SET DEFAULT '[]'::jsonb,
  ALTER COLUMN second_deposit_bonus_tiers SET DEFAULT '[]'::jsonb;

UPDATE public.platform_settings
SET inr_min_deposit = 300,
    inr_max_deposit = 25000,
    inr_bonus_rate = 0.06,
    first_deposit_minimum = 1000,
    first_deposit_bonus = 300,
    first_deposit_bonus_tiers = '[
      {"minimum": 1000, "bonus": 300},
      {"minimum": 3000, "bonus": 1000},
      {"minimum": 5000, "bonus": 2000},
      {"minimum": 8000, "bonus": 3000},
      {"minimum": 10000, "bonus": 5000},
      {"minimum": 12000, "bonus": 5500},
      {"minimum": 15000, "bonus": 8000},
      {"minimum": 25000, "bonus": 10000}
    ]'::jsonb,
    second_deposit_bonus_tiers = '[
      {"minimum": 1000, "bonus": 500},
      {"minimum": 3000, "bonus": 1500},
      {"minimum": 5000, "bonus": 2500},
      {"minimum": 8000, "bonus": 4000},
      {"minimum": 10000, "bonus": 5000},
      {"minimum": 12000, "bonus": 6000},
      {"minimum": 15000, "bonus": 7500},
      {"minimum": 25000, "bonus": 12500}
    ]'::jsonb,
    updated_at = now()
WHERE id = true;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'public.platform_settings'::regclass
      AND conname = 'platform_settings_inr_bonus_rate_check'
  ) THEN
    ALTER TABLE public.platform_settings
      ADD CONSTRAINT platform_settings_inr_bonus_rate_check
      CHECK (inr_bonus_rate >= 0 AND inr_bonus_rate < 1);
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'public.platform_settings'::regclass
      AND conname = 'platform_settings_first_deposit_bonus_tiers_check'
  ) THEN
    ALTER TABLE public.platform_settings
      ADD CONSTRAINT platform_settings_first_deposit_bonus_tiers_check
      CHECK (
        jsonb_typeof(first_deposit_bonus_tiers) = 'array'
        AND jsonb_array_length(first_deposit_bonus_tiers) BETWEEN 1 AND 20
      );
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'public.platform_settings'::regclass
      AND conname = 'platform_settings_second_deposit_bonus_tiers_check'
  ) THEN
    ALTER TABLE public.platform_settings
      ADD CONSTRAINT platform_settings_second_deposit_bonus_tiers_check
      CHECK (
        jsonb_typeof(second_deposit_bonus_tiers) = 'array'
        AND jsonb_array_length(second_deposit_bonus_tiers) BETWEEN 1 AND 20
      );
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.snapshot_deposit_bonus_rate()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  current_bonus_rate numeric;
BEGIN
  IF NEW.payment_method = 'upi' THEN
    SELECT s.inr_bonus_rate
    INTO current_bonus_rate
    FROM public.platform_settings AS s
    WHERE s.id = true;
  ELSIF NEW.payment_method = 'usdt' THEN
    SELECT u.bonus_rate
    INTO current_bonus_rate
    FROM public.usdt_deposit_settings AS u
    WHERE u.id = true;
  ELSE
    RETURN NEW;
  END IF;

  IF current_bonus_rate IS NULL THEN
    RAISE EXCEPTION 'Deposit bonus settings are unavailable.';
  END IF;

  NEW.bonus_rate_snapshot := current_bonus_rate;
  NEW.bonus := round(NEW.amount * current_bonus_rate, 2);
  RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.get_public_app_settings()
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT jsonb_build_object(
    'inr_min_deposit', s.inr_min_deposit,
    'inr_max_deposit', s.inr_max_deposit,
    'inr_bonus_rate', s.inr_bonus_rate,
    'inr_deposits_enabled', s.inr_deposits_enabled,
    'usdt_min_deposit', u.min_usdt_deposit,
    'usdt_max_deposit', u.max_usdt_deposit,
    'inr_per_usdt', u.inr_per_usdt,
    'bonus_rate', u.bonus_rate,
    'usdt_deposits_enabled', s.usdt_deposits_enabled,
    'usdt_trc20_address', s.usdt_trc20_address,
    'usdt_bsc20_address', s.usdt_bsc20_address,
    'min_withdrawal', s.min_withdrawal,
    'withdrawals_enabled', s.withdrawals_enabled,
    'withdrawal_methods', to_jsonb(s.withdrawal_methods),
    'first_deposit_minimum', s.first_deposit_minimum,
    'first_deposit_bonus', s.first_deposit_bonus,
    'first_deposit_bonus_tiers', s.first_deposit_bonus_tiers,
    'second_deposit_bonus_tiers', s.second_deposit_bonus_tiers,
    'referral_reward', s.referral_reward,
    'referral_enabled', s.referral_enabled,
    'referral_active', s.referral_enabled
      AND (s.referral_starts_at IS NULL OR s.referral_starts_at <= now())
      AND (s.referral_ends_at IS NULL OR s.referral_ends_at >= now()),
    'announcement_active', s.announcement_active,
    'announcement_title', s.announcement_title,
    'announcement_body', s.announcement_body,
    'support_contact', s.support_contact,
    'faqs', s.faqs
  )
  FROM public.platform_settings AS s
  CROSS JOIN public.usdt_deposit_settings AS u
  WHERE s.id = true AND u.id = true
$$;

REVOKE ALL ON FUNCTION public.get_public_app_settings() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_public_app_settings() TO anon, authenticated, service_role;

DO $$
BEGIN
  IF to_regprocedure('public.update_admin_app_settings_legacy(jsonb)') IS NULL
     AND to_regprocedure('public.update_admin_app_settings(jsonb)') IS NOT NULL THEN
    ALTER FUNCTION public.update_admin_app_settings(jsonb)
      RENAME TO update_admin_app_settings_legacy;
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.update_admin_app_settings(_settings jsonb)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  first_tiers jsonb;
  second_tiers jsonb;
  inr_rate numeric;
  first_minimum numeric;
  first_bonus numeric;
  tier jsonb;
  threshold numeric;
  tier_bonus numeric;
BEGIN
  IF NOT public.has_role(auth.uid(), 'admin') THEN
    RAISE EXCEPTION 'Forbidden';
  END IF;
  IF _settings IS NULL OR jsonb_typeof(_settings) <> 'object' THEN
    RAISE EXCEPTION 'Settings payload must be an object.';
  END IF;

  BEGIN
    inr_rate := (_settings ->> 'inr_bonus_rate')::numeric;
    first_tiers := _settings -> 'first_deposit_bonus_tiers';
    second_tiers := _settings -> 'second_deposit_bonus_tiers';
  EXCEPTION WHEN OTHERS THEN
    RAISE EXCEPTION 'INR deposit settings are invalid.';
  END;

  IF inr_rate IS NULL OR inr_rate < 0 OR inr_rate >= 1 THEN
    RAISE EXCEPTION 'Enter an INR cashback rate from 0 up to, but not including, 100%%.';
  END IF;
  IF jsonb_typeof(first_tiers) IS DISTINCT FROM 'array'
     OR jsonb_typeof(second_tiers) IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION 'Configure bonus tiers using JSON arrays.';
  END IF;
  IF jsonb_array_length(first_tiers) NOT BETWEEN 1 AND 20
     OR jsonb_array_length(second_tiers) NOT BETWEEN 1 AND 20 THEN
    RAISE EXCEPTION 'Configure between 1 and 20 bonus tiers for each deposit.';
  END IF;

  FOR tier IN
    SELECT value FROM jsonb_array_elements(first_tiers)
    UNION ALL
    SELECT value FROM jsonb_array_elements(second_tiers)
  LOOP
    IF jsonb_typeof(tier) IS DISTINCT FROM 'object'
       OR jsonb_typeof(tier -> 'minimum') IS DISTINCT FROM 'number'
       OR jsonb_typeof(tier -> 'bonus') IS DISTINCT FROM 'number' THEN
      RAISE EXCEPTION 'Each deposit bonus tier needs numeric minimum and bonus values.';
    END IF;
    threshold := (tier ->> 'minimum')::numeric;
    tier_bonus := (tier ->> 'bonus')::numeric;
    IF threshold < 1 OR threshold > 10000000 OR threshold <> trunc(threshold)
       OR tier_bonus < 0 OR tier_bonus > 10000000 THEN
      RAISE EXCEPTION 'Enter valid whole-number deposit thresholds and non-negative bonuses.';
    END IF;
  END LOOP;

  IF (
    SELECT count(DISTINCT (value ->> 'minimum')::numeric)
    FROM jsonb_array_elements(first_tiers)
  ) <> jsonb_array_length(first_tiers)
  OR (
    SELECT count(DISTINCT (value ->> 'minimum')::numeric)
    FROM jsonb_array_elements(second_tiers)
  ) <> jsonb_array_length(second_tiers) THEN
    RAISE EXCEPTION 'Deposit bonus thresholds must be unique.';
  END IF;

  SELECT (value ->> 'minimum')::numeric, (value ->> 'bonus')::numeric
  INTO first_minimum, first_bonus
  FROM jsonb_array_elements(first_tiers)
  ORDER BY (value ->> 'minimum')::numeric
  LIMIT 1;

  PERFORM public.update_admin_app_settings_legacy(
    _settings || jsonb_build_object(
      'first_deposit_minimum', first_minimum,
      'first_deposit_bonus', first_bonus
    )
  );

  UPDATE public.platform_settings
  SET inr_bonus_rate = inr_rate,
      first_deposit_bonus_tiers = first_tiers,
      second_deposit_bonus_tiers = second_tiers,
      updated_at = now(),
      updated_by = auth.uid()
  WHERE id = true;

  INSERT INTO public.admin_audit_log (actor_id, action, details)
  VALUES (
    auth.uid(),
    'inr_deposit_offers_updated',
    jsonb_build_object(
      'inr_bonus_rate', inr_rate,
      'first_deposit_bonus_tiers', first_tiers,
      'second_deposit_bonus_tiers', second_tiers
    )
  );
END;
$$;

REVOKE ALL ON FUNCTION public.update_admin_app_settings(jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.update_admin_app_settings(jsonb) TO authenticated;

CREATE OR REPLACE FUNCTION public.review_deposit(_id uuid, _approve boolean)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  d public.deposits%rowtype;
  is_first_approved_deposit boolean;
  approved_inr_deposit_count integer;
  first_tiers jsonb;
  second_tiers jsonb;
  first_bonus numeric := 0;
  second_bonus numeric := 0;
  inr_rate numeric;
  usdt_rate numeric;
  applied_bonus_rate numeric;
  is_admin boolean := coalesce(public.has_role(auth.uid(), 'admin'), false);
  local_admin_cutoff timestamptz;
BEGIN
  IF NOT is_admin THEN
    SELECT la.granted_at INTO local_admin_cutoff
    FROM public.local_admins AS la
    WHERE la.user_id = auth.uid() AND la.revoked_at IS NULL
    FOR SHARE;

    IF local_admin_cutoff IS NULL THEN
      RAISE EXCEPTION 'Admin access required.';
    END IF;
  END IF;

  SELECT *
  INTO d
  FROM public.deposits
  WHERE id = _id AND status = 'pending'
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Request not found or already reviewed.';
  END IF;
  IF NOT is_admin AND d.created_at <= local_admin_cutoff THEN
    RAISE EXCEPTION 'Local admins can only review deposits created after their access was granted.';
  END IF;
  IF coalesce(d.proof_path, '') = '' THEN
    RAISE EXCEPTION 'Payment proof has not been submitted.';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtext(d.user_id::text));

  SELECT NOT EXISTS (
    SELECT 1 FROM public.deposits AS prior
    WHERE prior.user_id = d.user_id
      AND prior.status = 'approved'
      AND prior.id <> d.id
  )
  INTO is_first_approved_deposit;

  SELECT count(*)::integer
  INTO approved_inr_deposit_count
  FROM public.deposits AS prior
  WHERE prior.user_id = d.user_id
    AND prior.payment_method = 'upi'
    AND prior.status = 'approved'
    AND prior.id <> d.id;

  SELECT s.first_deposit_bonus_tiers, s.second_deposit_bonus_tiers, s.inr_bonus_rate
  INTO first_tiers, second_tiers, inr_rate
  FROM public.platform_settings AS s
  WHERE s.id = true;
  SELECT u.bonus_rate INTO usdt_rate
  FROM public.usdt_deposit_settings AS u
  WHERE u.id = true;
  IF inr_rate IS NULL OR usdt_rate IS NULL THEN
    RAISE EXCEPTION 'Deposit bonus settings are unavailable.';
  END IF;

  applied_bonus_rate := CASE
    WHEN d.payment_method = 'upi' THEN coalesce(d.bonus_rate_snapshot, inr_rate)
    ELSE coalesce(d.bonus_rate_snapshot, usdt_rate)
  END;

  IF _approve AND d.payment_method = 'upi' AND approved_inr_deposit_count = 0 THEN
    SELECT (tier ->> 'bonus')::numeric INTO first_bonus
    FROM jsonb_array_elements(first_tiers) AS tiers(tier)
    WHERE d.amount >= (tier ->> 'minimum')::numeric
    ORDER BY (tier ->> 'minimum')::numeric DESC
    LIMIT 1;
  ELSIF _approve AND d.payment_method = 'upi' AND approved_inr_deposit_count = 1 THEN
    SELECT (tier ->> 'bonus')::numeric INTO second_bonus
    FROM jsonb_array_elements(second_tiers) AS tiers(tier)
    WHERE d.amount >= (tier ->> 'minimum')::numeric
    ORDER BY (tier ->> 'minimum')::numeric DESC
    LIMIT 1;
  END IF;

  UPDATE public.deposits
  SET status = CASE WHEN _approve THEN 'approved' ELSE 'rejected' END,
      reviewed_at = now(),
      bonus = CASE WHEN _approve THEN round(d.amount * applied_bonus_rate, 2) ELSE 0 END,
      extra_bonus = CASE
        WHEN NOT _approve OR d.payment_method <> 'upi' THEN 0
        WHEN approved_inr_deposit_count = 0 THEN coalesce(first_bonus, 0)
        WHEN approved_inr_deposit_count = 1 THEN coalesce(second_bonus, 0)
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
COMMIT;
