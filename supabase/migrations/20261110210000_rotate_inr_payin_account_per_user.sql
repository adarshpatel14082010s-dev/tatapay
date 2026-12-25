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

  UPDATE public.deposits
  SET status = 'expired'
  WHERE user_id = uid
    AND payment_method = 'upi'
    AND status = 'pending'
    AND proof_path = ''
    AND expires_at <= now();

  IF _amount IS NULL
     OR _amount::text IN ('NaN', 'Infinity', '-Infinity')
     OR _amount < 300
     OR _amount > 10000
     OR _amount <> trunc(_amount) THEN
    RAISE EXCEPTION 'INR deposit amount must be a whole amount between 300 and 10000.';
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

  SELECT d.receiver_account_id
  INTO previous_receiver_id
  FROM public.deposits AS d
  WHERE d.user_id = uid
    AND d.payment_method = 'upi'
    AND d.receiver_account_id IS NOT NULL
  ORDER BY d.created_at DESC, d.id DESC
  LIMIT 1;

  SELECT * INTO receiver
  FROM public.payin_accounts AS p
  WHERE p.is_active = true
    AND p.id IS DISTINCT FROM previous_receiver_id
  ORDER BY random()
  LIMIT 1;

  IF NOT FOUND THEN
    SELECT * INTO receiver
    FROM public.payin_accounts
    WHERE is_active = true
    ORDER BY random()
    LIMIT 1;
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

NOTIFY pgrst, 'reload schema';
