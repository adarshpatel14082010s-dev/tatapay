CREATE TABLE public.wallet_credits (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  request_id uuid NOT NULL UNIQUE,
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  amount numeric(12, 2) NOT NULL CHECK (amount > 0 AND amount <= 10000000),
  reason text NOT NULL CHECK (char_length(btrim(reason)) BETWEEN 3 AND 500),
  created_by uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX wallet_credits_user_created_at_idx
  ON public.wallet_credits (user_id, created_at DESC);

ALTER TABLE public.wallet_credits ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.wallet_credits FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.wallet_credits TO authenticated;

CREATE POLICY "Users and admins can read wallet credits"
  ON public.wallet_credits
  FOR SELECT
  TO authenticated
  USING (user_id = auth.uid() OR public.has_role(auth.uid(), 'admin'));

CREATE OR REPLACE FUNCTION public.admin_find_user_for_wallet_credit(_unique_id text)
RETURNS TABLE(user_id uuid, unique_id text, phone text)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT public.has_role(auth.uid(), 'admin') THEN
    RAISE EXCEPTION 'Admin access required.';
  END IF;
  IF _unique_id IS NULL OR length(btrim(_unique_id)) < 2 OR length(btrim(_unique_id)) > 32 THEN
    RAISE EXCEPTION 'Enter a valid MintPay user ID.';
  END IF;

  RETURN QUERY
  SELECT p.id, p.unique_id, p.phone
  FROM public.profiles AS p
  WHERE p.unique_id = upper(btrim(_unique_id));
END;
$$;

REVOKE ALL ON FUNCTION public.admin_find_user_for_wallet_credit(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_find_user_for_wallet_credit(text) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_add_wallet_credit(
  _request_id uuid,
  _user_id uuid,
  _amount numeric,
  _reason text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  admin_id uuid := auth.uid();
  credit_id uuid;
  existing_id uuid;
  normalized_reason text := btrim(coalesce(_reason, ''));
BEGIN
  IF admin_id IS NULL OR NOT public.has_role(admin_id, 'admin') THEN
    RAISE EXCEPTION 'Admin access required.';
  END IF;
  IF _request_id IS NULL THEN
    RAISE EXCEPTION 'A request ID is required.';
  END IF;
  IF _user_id IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.profiles AS p WHERE p.id = _user_id
  ) THEN
    RAISE EXCEPTION 'The selected user was not found.';
  END IF;
  IF _amount IS NULL OR _amount <= 0 OR _amount > 10000000 OR round(_amount, 2) <> _amount THEN
    RAISE EXCEPTION 'Enter a valid credit amount with no more than two decimal places.';
  END IF;
  IF length(normalized_reason) < 3 OR length(normalized_reason) > 500 THEN
    RAISE EXCEPTION 'Enter a reason between 3 and 500 characters.';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtext(_user_id::text));
  INSERT INTO public.wallet_credits (request_id, user_id, amount, reason, created_by)
  VALUES (_request_id, _user_id, _amount, normalized_reason, admin_id)
  ON CONFLICT (request_id) DO NOTHING
  RETURNING id INTO credit_id;

  IF credit_id IS NOT NULL THEN
    RETURN credit_id;
  END IF;

  SELECT wc.id INTO existing_id
  FROM public.wallet_credits AS wc
  WHERE wc.request_id = _request_id
    AND wc.user_id = _user_id
    AND wc.amount = _amount
    AND wc.reason = normalized_reason
    AND wc.created_by = admin_id;
  IF existing_id IS NULL THEN
    RAISE EXCEPTION 'This credit request ID has already been used with different details.';
  END IF;
  RETURN existing_id;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_add_wallet_credit(uuid, uuid, numeric, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_add_wallet_credit(uuid, uuid, numeric, text) TO authenticated;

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
  ) AND NOT EXISTS (
    SELECT 1 FROM public.wallet_credits
    WHERE user_id = uid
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
  + coalesce((
    SELECT sum(amount) FROM public.wallet_credits
    WHERE user_id = uid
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
