CREATE OR REPLACE FUNCTION public.request_withdrawal(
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
  normalized_account text;
  bank_details jsonb;
  account_holder_name text;
  account_number text;
  ifsc text;
  nid uuid;
BEGIN
  IF uid IS NULL THEN
    RAISE EXCEPTION 'Not signed in';
  END IF;
  IF _method IS NULL OR _method NOT IN ('UPI', 'Bank transfer') THEN
    RAISE EXCEPTION 'Choose UPI or bank transfer.';
  END IF;

  IF _method = 'UPI' THEN
    normalized_account := trim(coalesce(_account, ''));
    IF length(normalized_account) > 100
      OR normalized_account !~ '^[A-Za-z0-9._-]{2,100}@[A-Za-z0-9.-]{2,64}$' THEN
      RAISE EXCEPTION 'Enter a valid UPI ID.';
    END IF;
  ELSE
    IF _account IS NULL OR length(_account) > 512 THEN
      RAISE EXCEPTION 'Enter valid bank transfer details.';
    END IF;
    BEGIN
      bank_details := _account::jsonb;
    EXCEPTION WHEN invalid_text_representation THEN
      RAISE EXCEPTION 'Enter valid bank transfer details.';
    END;
    IF bank_details IS NULL OR jsonb_typeof(bank_details) <> 'object' THEN
      RAISE EXCEPTION 'Enter valid bank transfer details.';
    END IF;

    account_holder_name := trim(coalesce(bank_details ->> 'account_holder_name', ''));
    account_number := trim(coalesce(bank_details ->> 'account_number', ''));
    ifsc := upper(trim(coalesce(bank_details ->> 'ifsc', '')));
    IF length(account_holder_name) < 2 OR length(account_holder_name) > 100
      OR account_number !~ '^[0-9]{6,20}$'
      OR ifsc !~ '^[A-Z]{4}0[A-Z0-9]{6}$' THEN
      RAISE EXCEPTION 'Enter a valid account holder name, account number, and IFSC.';
    END IF;

    normalized_account := jsonb_build_object(
      'account_holder_name', account_holder_name,
      'account_number', account_number,
      'ifsc', ifsc
    )::text;
  END IF;

  SELECT s.min_withdrawal, s.withdrawals_enabled
  INTO minimum_withdrawal, enabled
  FROM public.platform_settings AS s
  WHERE s.id = true;
  IF NOT enabled THEN
    RAISE EXCEPTION 'Withdrawals are temporarily unavailable.';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtext(uid::text));
  IF NOT EXISTS (
    SELECT 1 FROM public.deposits
    WHERE user_id = uid AND status = 'approved'
  ) THEN
    RAISE EXCEPTION 'Make your first deposit and wait for approval before withdrawing.';
  END IF;

  SELECT coalesce((
    SELECT sum(amount + coalesce(bonus, 0) + coalesce(extra_bonus, 0))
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

  bal := round(bal, 2);
  IF bal <= 0 THEN
    RAISE EXCEPTION 'No available balance to withdraw.';
  END IF;
  IF bal < minimum_withdrawal THEN
    RAISE EXCEPTION 'Available balance must be at least %.', minimum_withdrawal;
  END IF;

  INSERT INTO public.withdrawals (user_id, amount, method, account)
  VALUES (uid, bal, _method, normalized_account)
  RETURNING id INTO nid;
  RETURN nid;
END;
$$;

REVOKE ALL ON FUNCTION public.request_withdrawal(text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.request_withdrawal(text, text) TO authenticated;
