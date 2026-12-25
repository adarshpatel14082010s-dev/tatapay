CREATE TABLE IF NOT EXISTS public.platform_settings (
  id boolean PRIMARY KEY DEFAULT true CHECK (id),
  inr_min_deposit numeric NOT NULL DEFAULT 300 CHECK (inr_min_deposit >= 1),
  inr_max_deposit numeric NOT NULL DEFAULT 10000 CHECK (inr_max_deposit >= inr_min_deposit),
  usdt_deposits_enabled boolean NOT NULL DEFAULT true,
  usdt_trc20_address text NOT NULL DEFAULT 'TVmmpq1cncD64RAXtJT5pyj12LhWBVQaV9',
  usdt_bsc20_address text NOT NULL DEFAULT '0xEace8ad4fdec0957803F117f0Ccfc0414C1d4131',
  inr_deposits_enabled boolean NOT NULL DEFAULT true,
  min_withdrawal numeric NOT NULL DEFAULT 100 CHECK (min_withdrawal >= 1),
  withdrawals_enabled boolean NOT NULL DEFAULT true,
  withdrawal_methods text[] NOT NULL DEFAULT ARRAY['Mobikwik', 'MoneyView', 'Paytm', 'Freecharge', 'Navi'],
  first_deposit_minimum numeric NOT NULL DEFAULT 500 CHECK (first_deposit_minimum >= 0),
  first_deposit_bonus numeric NOT NULL DEFAULT 200 CHECK (first_deposit_bonus >= 0),
  referral_reward numeric NOT NULL DEFAULT 50 CHECK (referral_reward >= 0),
  referral_enabled boolean NOT NULL DEFAULT true,
  referral_starts_at timestamptz,
  referral_ends_at timestamptz,
  announcement_active boolean NOT NULL DEFAULT false,
  announcement_title text NOT NULL DEFAULT '',
  announcement_body text NOT NULL DEFAULT '',
  support_contact text NOT NULL DEFAULT 'https://t.me/TataPaysupport',
  faqs jsonb NOT NULL DEFAULT '[]'::jsonb CHECK (jsonb_typeof(faqs) = 'array'),
  updated_at timestamptz NOT NULL DEFAULT now(),
  updated_by uuid REFERENCES auth.users(id)
);

INSERT INTO public.platform_settings (id) VALUES (true) ON CONFLICT (id) DO NOTHING;

ALTER TABLE public.platform_settings ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.platform_settings FROM PUBLIC, anon, authenticated;
GRANT ALL ON TABLE public.platform_settings TO service_role;

ALTER TABLE public.deposits
  DROP CONSTRAINT IF EXISTS deposits_amount_check;
ALTER TABLE public.deposits
  ADD CONSTRAINT deposits_amount_check CHECK (amount > 0);
ALTER TABLE public.deposits
  ADD COLUMN IF NOT EXISTS receiver_address text;

CREATE TABLE IF NOT EXISTS public.admin_audit_log (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  actor_id uuid NOT NULL REFERENCES auth.users(id),
  action text NOT NULL,
  details jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.admin_audit_log ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.admin_audit_log FROM PUBLIC, anon, authenticated;
GRANT ALL ON TABLE public.admin_audit_log TO service_role;

ALTER TABLE public.referrals
  DROP CONSTRAINT IF EXISTS referrals_reward_amount_check;
ALTER TABLE public.referrals
  ALTER COLUMN reward_amount DROP DEFAULT;
ALTER TABLE public.referrals
  ADD CONSTRAINT referrals_reward_amount_nonnegative CHECK (reward_amount >= 0);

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

CREATE OR REPLACE FUNCTION public.get_admin_app_settings()
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF NOT public.has_role(auth.uid(), 'admin') THEN
    RAISE EXCEPTION 'Forbidden';
  END IF;
  RETURN (
    SELECT public.get_public_app_settings() || jsonb_build_object(
      'referral_starts_at', s.referral_starts_at,
      'referral_ends_at', s.referral_ends_at,
      'updated_at', s.updated_at
    )
    FROM public.platform_settings AS s
    WHERE s.id = true
  );
END;
$$;

REVOKE ALL ON FUNCTION public.get_admin_app_settings() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_admin_app_settings() TO authenticated;

CREATE OR REPLACE FUNCTION public.update_admin_app_settings(_settings jsonb)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  current_settings public.platform_settings%rowtype;
  minimum_inr numeric;
  maximum_inr numeric;
  minimum_usdt numeric;
  maximum_usdt numeric;
  usdt_rate numeric;
  bonus numeric;
  minimum_withdrawal numeric;
  first_deposit_minimum numeric;
  first_deposit_bonus numeric;
  referral_amount numeric;
  methods text[];
  questions jsonb;
  start_time timestamptz;
  end_time timestamptz;
  trc20_address text;
  bsc20_address text;
BEGIN
  IF NOT public.has_role(auth.uid(), 'admin') THEN
    RAISE EXCEPTION 'Forbidden';
  END IF;
  IF _settings IS NULL OR jsonb_typeof(_settings) <> 'object' THEN
    RAISE EXCEPTION 'Settings payload must be an object.';
  END IF;

  BEGIN
    minimum_inr := (_settings ->> 'inr_min_deposit')::numeric;
    maximum_inr := (_settings ->> 'inr_max_deposit')::numeric;
    minimum_usdt := (_settings ->> 'usdt_min_deposit')::numeric;
    maximum_usdt := (_settings ->> 'usdt_max_deposit')::numeric;
    usdt_rate := (_settings ->> 'inr_per_usdt')::numeric;
    bonus := (_settings ->> 'bonus_rate')::numeric;
    minimum_withdrawal := (_settings ->> 'min_withdrawal')::numeric;
    first_deposit_minimum := (_settings ->> 'first_deposit_minimum')::numeric;
    first_deposit_bonus := (_settings ->> 'first_deposit_bonus')::numeric;
    referral_amount := (_settings ->> 'referral_reward')::numeric;
    trc20_address := btrim(_settings ->> 'usdt_trc20_address');
    bsc20_address := btrim(_settings ->> 'usdt_bsc20_address');
    methods := ARRAY(SELECT jsonb_array_elements_text(_settings -> 'withdrawal_methods'));
    questions := _settings -> 'faqs';
    start_time := NULLIF(_settings ->> 'referral_starts_at', '')::timestamptz;
    end_time := NULLIF(_settings ->> 'referral_ends_at', '')::timestamptz;
  EXCEPTION WHEN OTHERS THEN
    RAISE EXCEPTION 'Settings contain an invalid number, date, method, or FAQ list.';
  END;

  IF minimum_inr < 1 OR minimum_inr <> trunc(minimum_inr)
     OR maximum_inr < minimum_inr OR maximum_inr <> trunc(maximum_inr)
     OR maximum_inr > 10000000 THEN
    RAISE EXCEPTION 'Enter a valid whole-number INR deposit range.';
  END IF;
  IF minimum_usdt < 1 OR maximum_usdt < minimum_usdt OR maximum_usdt > 100000000 THEN
    RAISE EXCEPTION 'Enter a valid USDT deposit range.';
  END IF;
  IF usdt_rate <= 0 OR usdt_rate > 1000000 OR bonus < 0 OR bonus >= 1 THEN
    RAISE EXCEPTION 'Enter a valid USDT rate and bonus rate (0 to less than 100%%).';
  END IF;
  IF trc20_address IS NULL OR bsc20_address IS NULL
     OR length(trc20_address) > 128 OR (trc20_address <> '' AND trc20_address !~ '^T[1-9A-HJ-NP-Za-km-z]{33}$')
     OR length(bsc20_address) > 128 OR (bsc20_address <> '' AND bsc20_address !~ '^0x[0-9A-Fa-f]{40}$') THEN
    RAISE EXCEPTION 'Enter a valid TRC20 and BSC receiving address, or leave it empty.';
  END IF;
  IF minimum_withdrawal < 1 OR minimum_withdrawal > 10000000
     OR referral_amount < 0 OR referral_amount > 10000000
     OR first_deposit_minimum < 0 OR first_deposit_minimum > 10000000
     OR first_deposit_bonus < 0 OR first_deposit_bonus > 10000000 THEN
    RAISE EXCEPTION 'Enter a valid withdrawal minimum and referral reward.';
  END IF;
  IF methods IS NULL OR cardinality(methods) = 0 OR cardinality(methods) > 5
     OR array_position(methods, NULL::text) IS NOT NULL
     OR EXISTS (
       SELECT 1 FROM unnest(methods) AS m
       WHERE m NOT IN ('Mobikwik', 'MoneyView', 'Paytm', 'Freecharge', 'Navi')
     ) THEN
    RAISE EXCEPTION 'Select one or more valid withdrawal methods.';
  END IF;
  IF start_time IS NOT NULL AND end_time IS NOT NULL AND end_time < start_time THEN
    RAISE EXCEPTION 'Referral campaign end must be after its start.';
  END IF;
  IF questions IS NULL OR jsonb_typeof(questions) <> 'array' THEN
    RAISE EXCEPTION 'FAQ settings must be a JSON array.';
  END IF;
  IF jsonb_array_length(questions) > 50
     OR EXISTS (
       SELECT 1 FROM jsonb_array_elements(questions) AS faq
       WHERE jsonb_typeof(faq) IS DISTINCT FROM 'object'
          OR jsonb_typeof(faq -> 'question') IS DISTINCT FROM 'string'
          OR jsonb_typeof(faq -> 'answer') IS DISTINCT FROM 'string'
          OR length(faq ->> 'question') > 200
          OR length(faq ->> 'answer') > 1000
     )
     OR length(coalesce(_settings ->> 'announcement_title', '')) > 120
     OR length(coalesce(_settings ->> 'announcement_body', '')) > 2000
     OR length(coalesce(_settings ->> 'support_contact', '')) > 200 THEN
    RAISE EXCEPTION 'Announcement, support, or FAQ content exceeds allowed limits.';
  END IF;

  SELECT * INTO current_settings FROM public.platform_settings WHERE id = true FOR UPDATE;
  UPDATE public.platform_settings
  SET inr_min_deposit = minimum_inr,
      inr_max_deposit = maximum_inr,
      inr_deposits_enabled = (_settings ->> 'inr_deposits_enabled')::boolean,
      usdt_deposits_enabled = (_settings ->> 'usdt_deposits_enabled')::boolean,
      usdt_trc20_address = trc20_address,
      usdt_bsc20_address = bsc20_address,
      min_withdrawal = minimum_withdrawal,
      withdrawals_enabled = (_settings ->> 'withdrawals_enabled')::boolean,
      withdrawal_methods = methods,
      first_deposit_minimum = first_deposit_minimum,
      first_deposit_bonus = first_deposit_bonus,
      referral_reward = referral_amount,
      referral_enabled = (_settings ->> 'referral_enabled')::boolean,
      referral_starts_at = start_time,
      referral_ends_at = end_time,
      announcement_active = (_settings ->> 'announcement_active')::boolean,
      announcement_title = coalesce(_settings ->> 'announcement_title', ''),
      announcement_body = coalesce(_settings ->> 'announcement_body', ''),
      support_contact = coalesce(_settings ->> 'support_contact', ''),
      faqs = questions,
      updated_at = now(),
      updated_by = auth.uid()
  WHERE id = true;

  UPDATE public.usdt_deposit_settings
  SET min_usdt_deposit = minimum_usdt,
      max_usdt_deposit = maximum_usdt,
      inr_per_usdt = usdt_rate,
      bonus_rate = bonus
  WHERE id = true;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'USDT deposit settings are unavailable.';
  END IF;

  INSERT INTO public.admin_audit_log (actor_id, action, details)
  VALUES (
    auth.uid(),
    'platform_settings_updated',
    jsonb_build_object('before', to_jsonb(current_settings), 'after', _settings)
  );
END;
$$;

REVOKE ALL ON FUNCTION public.update_admin_app_settings(jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.update_admin_app_settings(jsonb) TO authenticated;

CREATE OR REPLACE FUNCTION public.get_admin_audit_log()
RETURNS TABLE (id bigint, actor_id uuid, action text, details jsonb, created_at timestamptz)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF NOT public.has_role(auth.uid(), 'admin') THEN
    RAISE EXCEPTION 'Forbidden';
  END IF;
  RETURN QUERY
  SELECT a.id, a.actor_id, a.action, a.details, a.created_at
  FROM public.admin_audit_log AS a
  ORDER BY a.created_at DESC
  LIMIT 100;
END;
$$;

REVOKE ALL ON FUNCTION public.get_admin_audit_log() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_admin_audit_log() TO authenticated;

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
  uid uuid := auth.uid();
  bal numeric;
  minimum_withdrawal numeric;
  enabled boolean;
  methods text[];
  nid uuid;
BEGIN
  IF uid IS NULL THEN
    RAISE EXCEPTION 'Not signed in';
  END IF;
  IF _amount IS NULL OR _amount::text IN ('NaN', 'Infinity', '-Infinity') OR _amount <= 0 THEN
    RAISE EXCEPTION 'Invalid amount';
  END IF;
  SELECT s.min_withdrawal, s.withdrawals_enabled, s.withdrawal_methods
  INTO minimum_withdrawal, enabled, methods
  FROM public.platform_settings AS s WHERE s.id = true;
  IF NOT enabled THEN
    RAISE EXCEPTION 'Withdrawals are temporarily unavailable.';
  END IF;
  IF _amount < minimum_withdrawal THEN
    RAISE EXCEPTION 'Minimum withdrawal amount is %.', minimum_withdrawal;
  END IF;
  IF _method IS NULL OR NOT (_method = ANY(methods)) THEN
    RAISE EXCEPTION 'Select an available withdrawal method.';
  END IF;
  IF length(trim(coalesce(_account, ''))) < 3 OR length(_account) > 100 THEN
    RAISE EXCEPTION 'Invalid account';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtext(uid::text));
  IF NOT EXISTS (
    SELECT 1 FROM public.deposits
    WHERE user_id = uid AND status = 'approved'
  ) THEN
    RAISE EXCEPTION 'Make your first deposit and wait for approval before withdrawing.';
  END IF;

  SELECT coalesce((
    SELECT sum(amount + coalesce(bonus, 0) + extra_bonus)
    FROM public.deposits
    WHERE user_id = uid AND status = 'approved'
  ), 0)
  + coalesce((SELECT signup_bonus FROM public.profiles WHERE id = uid), 0)
  + coalesce((
    SELECT sum(reward_amount) FROM public.referrals
    WHERE referrer_id = uid AND status = 'earned'
  ), 0)
  - coalesce((
    SELECT sum(amount) FROM public.withdrawals
    WHERE user_id = uid AND status <> 'rejected'
  ), 0)
  INTO bal;

  IF _amount > bal THEN
    RAISE EXCEPTION 'Insufficient balance';
  END IF;
  INSERT INTO public.withdrawals (user_id, amount, method, account)
  VALUES (uid, _amount, left(_method, 30), trim(_account))
  RETURNING id INTO nid;
  RETURN nid;
END;
$$;

REVOKE ALL ON FUNCTION public.request_withdrawal(numeric, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.request_withdrawal(numeric, text, text) TO authenticated;

CREATE OR REPLACE FUNCTION public.get_usdt_deposit_settings()
RETURNS TABLE (min_usdt_deposit text, max_usdt_deposit text, inr_per_usdt text, bonus_rate text)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT u.min_usdt_deposit::text, u.max_usdt_deposit::text, u.inr_per_usdt::text, u.bonus_rate::text
  FROM public.usdt_deposit_settings AS u
  WHERE u.id = true
    AND EXISTS (
      SELECT 1 FROM public.platform_settings AS s
      WHERE s.id = true AND s.usdt_deposits_enabled
    )
$$;

REVOKE ALL ON FUNCTION public.get_usdt_deposit_settings() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_usdt_deposit_settings() TO anon, authenticated;

DROP FUNCTION IF EXISTS public.create_deposit_order(numeric, text, text);
CREATE OR REPLACE FUNCTION public.create_deposit_order(
  _amount numeric,
  _payer_wallet text,
  _payer_account text
)
RETURNS TABLE (
  order_no text,
  order_amount numeric,
  order_payee_name text,
  order_upi_id text,
  order_receiver_id uuid,
  order_payer_wallet text,
  order_payer_account text,
  order_created_at timestamptz,
  order_expires_at timestamptz
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  uid uuid := auth.uid();
  receiver public.payin_accounts%rowtype;
  previous_receiver_id uuid;
  minimum_inr numeric;
  maximum_inr numeric;
  deposits_enabled boolean;
  new_order_no text;
  new_expires_at timestamptz;
  normalized_payer_account text := NULLIF(btrim(_payer_account), '');
BEGIN
  IF uid IS NULL THEN
    RAISE EXCEPTION 'Sign in to create an order.';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = uid) THEN
    RAISE EXCEPTION 'Account validation failed. Order blocked.';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtext(uid::text));
  SELECT s.inr_min_deposit, s.inr_max_deposit, s.inr_deposits_enabled
  INTO minimum_inr, maximum_inr, deposits_enabled
  FROM public.platform_settings AS s WHERE s.id = true;
  IF NOT deposits_enabled THEN
    RAISE EXCEPTION 'INR deposits are temporarily unavailable.';
  END IF;
  UPDATE public.deposits
  SET status = 'expired'
  WHERE user_id = uid
    AND payment_method = 'upi'
    AND status = 'pending'
    AND proof_path = ''
    AND expires_at <= now();

  IF _amount IS NULL
     OR _amount::text IN ('NaN', 'Infinity', '-Infinity')
     OR _amount < minimum_inr
     OR _amount > maximum_inr
     OR _amount <> trunc(_amount) THEN
    RAISE EXCEPTION 'INR deposit amount must be a whole amount between % and %.', minimum_inr, maximum_inr;
  END IF;
  IF _payer_wallet IS NULL
     OR _payer_wallet NOT IN ('Freecharge', 'Mobikwik', 'Paytm', 'MoneyView') THEN
    RAISE EXCEPTION 'Select a valid payment wallet.';
  END IF;
  IF normalized_payer_account IS NOT NULL
     AND (
       length(normalized_payer_account) < 6
       OR length(normalized_payer_account) > 100
       OR normalized_payer_account !~ '^[A-Za-z0-9._+@ -]+$'
     ) THEN
    RAISE EXCEPTION 'Enter a valid account number or UPI ID.';
  END IF;

  SELECT d.receiver_account_id INTO previous_receiver_id
  FROM public.deposits AS d
  WHERE d.user_id = uid AND d.payment_method = 'upi' AND d.receiver_account_id IS NOT NULL
  ORDER BY d.created_at DESC, d.id DESC
  LIMIT 1;

  SELECT * INTO receiver FROM public.payin_accounts AS p
  WHERE p.is_active = true AND p.id IS DISTINCT FROM previous_receiver_id
  ORDER BY random() LIMIT 1;
  IF NOT FOUND THEN
    SELECT * INTO receiver FROM public.payin_accounts
    WHERE is_active = true ORDER BY random() LIMIT 1;
  END IF;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'No payment receiver is available right now. Order blocked.';
  END IF;

  new_order_no := 'R' || to_char(now() AT TIME ZONE 'UTC', 'YYYYMMDDHH24MISS')
    || lpad(floor(random() * 10000000000)::text, 10, '0');
  new_expires_at := now() + interval '15 minutes';

  INSERT INTO public.deposits (
    user_id, amount, status, utr, proof_path, payment_method,
    receiver_account_id, order_no, expires_at, payer_wallet, payer_account
  )
  VALUES (
    uid, _amount, 'pending', new_order_no, '', 'upi',
    receiver.id, new_order_no, new_expires_at, _payer_wallet, normalized_payer_account
  );
  RETURN QUERY SELECT
    new_order_no, _amount, receiver.payee_name, receiver.upi_id, receiver.id,
    _payer_wallet, normalized_payer_account, now(), new_expires_at;
END;
$$;

REVOKE ALL ON FUNCTION public.create_deposit_order(numeric, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_deposit_order(numeric, text, text) TO authenticated;

DROP FUNCTION IF EXISTS public.create_usdt_order(numeric, text);

CREATE FUNCTION public.create_usdt_order(_amount numeric, _network text)
RETURNS TABLE (order_no text, order_amount text, inr_value text, order_network text, order_address text, order_created_at timestamptz)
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
  receiving_address text;
BEGIN
  IF uid IS NULL THEN
    RAISE EXCEPTION 'Sign in to continue.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.platform_settings WHERE id = true AND usdt_deposits_enabled
  ) THEN
    RAISE EXCEPTION 'USDT deposits are temporarily unavailable.';
  END IF;
  SELECT min_usdt_deposit, max_usdt_deposit, inr_per_usdt
  INTO minimum_amount, maximum_amount, exchange_rate
  FROM public.usdt_deposit_settings WHERE id = true;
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
    WHEN 'trc20' THEN usdt_trc20_address
    WHEN 'bsc20' THEN usdt_bsc20_address
  END INTO receiving_address
  FROM public.platform_settings WHERE id = true;
  IF coalesce(receiving_address, '') = '' THEN
    RAISE EXCEPTION 'The receiving address for this network is not configured.';
  END IF;
  IF _amount <= 0 THEN
    RAISE EXCEPTION 'Enter a positive USDT amount.';
  END IF;

  order_number := 'U' || to_char(now() AT TIME ZONE 'UTC', 'YYYYMMDDHH24MISS')
    || lpad(floor(random() * 1000000)::text, 6, '0');
  inr_amount := round(_amount * exchange_rate, 2);
  INSERT INTO public.deposits (user_id, amount, status, utr, proof_path, payment_method, network, receiver_address)
  VALUES (uid, inr_amount, 'pending', order_number, '', 'usdt', _network, receiving_address);
  RETURN QUERY SELECT order_number, _amount::text, inr_amount::text, _network, receiving_address, now();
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
BEGIN
  IF NOT public.has_role(auth.uid(), 'admin') THEN
    RAISE EXCEPTION 'Forbidden';
  END IF;
  SELECT * INTO d FROM public.deposits
  WHERE id = _id AND status = 'pending' FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Request not found or already reviewed.';
  END IF;
  IF coalesce(d.proof_path, '') = '' THEN
    RAISE EXCEPTION 'Payment proof has not been submitted.';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtext(d.user_id::text));
  SELECT NOT EXISTS (
    SELECT 1 FROM public.deposits AS prior
    WHERE prior.user_id = d.user_id AND prior.status = 'approved' AND prior.id <> d.id
  ) INTO is_first_approved_deposit;
  SELECT first_deposit_minimum, first_deposit_bonus
  INTO first_minimum, first_bonus
  FROM public.platform_settings WHERE id = true;
  SELECT bonus_rate INTO deposit_bonus_rate
  FROM public.usdt_deposit_settings WHERE id = true;

  UPDATE public.deposits
  SET status = CASE WHEN _approve THEN 'approved' ELSE 'rejected' END,
      reviewed_at = now(),
      bonus = CASE WHEN _approve THEN round(d.amount * deposit_bonus_rate, 2) ELSE 0 END,
      extra_bonus = CASE
        WHEN _approve AND is_first_approved_deposit
          AND d.amount >= first_minimum
        THEN first_bonus
        ELSE 0
      END
  WHERE id = _id;

  IF _approve AND is_first_approved_deposit THEN
    UPDATE public.referrals
    SET status = 'earned', earned_at = coalesce(earned_at, now())
    WHERE referee_id = d.user_id AND status = 'pending';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.review_deposit(uuid, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.review_deposit(uuid, boolean) TO authenticated;

NOTIFY pgrst, 'reload schema';
