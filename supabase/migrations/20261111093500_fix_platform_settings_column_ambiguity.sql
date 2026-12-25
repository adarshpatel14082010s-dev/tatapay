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
  v_first_deposit_minimum numeric;
  v_first_deposit_bonus numeric;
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
    v_first_deposit_minimum := (_settings ->> 'first_deposit_minimum')::numeric;
    v_first_deposit_bonus := (_settings ->> 'first_deposit_bonus')::numeric;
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
     OR v_first_deposit_minimum < 0 OR v_first_deposit_minimum > 10000000
     OR v_first_deposit_bonus < 0 OR v_first_deposit_bonus > 10000000 THEN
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
  UPDATE public.platform_settings AS settings
  SET inr_min_deposit = minimum_inr,
      inr_max_deposit = maximum_inr,
      inr_deposits_enabled = (_settings ->> 'inr_deposits_enabled')::boolean,
      usdt_deposits_enabled = (_settings ->> 'usdt_deposits_enabled')::boolean,
      usdt_trc20_address = trc20_address,
      usdt_bsc20_address = bsc20_address,
      min_withdrawal = minimum_withdrawal,
      withdrawals_enabled = (_settings ->> 'withdrawals_enabled')::boolean,
      withdrawal_methods = methods,
      first_deposit_minimum = v_first_deposit_minimum,
      first_deposit_bonus = v_first_deposit_bonus,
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
  WHERE settings.id = true;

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

NOTIFY pgrst, 'reload schema';
