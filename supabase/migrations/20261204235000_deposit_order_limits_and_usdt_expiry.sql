ALTER TABLE public.deposits
  ADD COLUMN IF NOT EXISTS cancelled_at timestamptz;

UPDATE public.deposits
SET expires_at = created_at + interval '15 minutes'
WHERE payment_method = 'usdt'
  AND status = 'pending'
  AND expires_at IS NULL;

UPDATE public.deposits
SET status = 'expired'
WHERE payment_method = 'usdt'
  AND status = 'pending'
  AND coalesce(proof_path, '') = ''
  AND expires_at <= now();

CREATE OR REPLACE FUNCTION public.enforce_unpaid_inr_order_limit()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  recent_cancel_count integer;
  last_cancelled_at timestamptz;
BEGIN
  IF NEW.payment_method <> 'upi' OR NEW.order_no IS NULL THEN
    RETURN NEW;
  END IF;

  SELECT count(*), max(recent.cancelled_at)
  INTO recent_cancel_count, last_cancelled_at
  FROM (
    SELECT d.cancelled_at
    FROM public.deposits AS d
    WHERE d.user_id = NEW.user_id
      AND d.payment_method = 'upi'
      AND d.status = 'cancelled'
      AND d.cancelled_at >= now() - interval '1 hour'
    ORDER BY d.cancelled_at DESC
    LIMIT 3
  ) AS recent;

  IF recent_cancel_count >= 3
     AND last_cancelled_at + interval '1 hour' > now() THEN
    RAISE EXCEPTION 'You cancelled 3 INR deposit orders within one hour. Try again after one hour.';
  END IF;

  RETURN NEW;
END;
$$;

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
  active_order_count integer;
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
  FROM public.platform_settings AS s
  WHERE s.id = true;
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

  SELECT count(*)
  INTO active_order_count
  FROM public.deposits AS d
  WHERE d.user_id = uid
    AND d.payment_method = 'upi'
    AND d.status = 'pending'
    AND coalesce(d.proof_path, '') = ''
    AND d.expires_at > now();
  IF active_order_count >= 3 THEN
    RAISE EXCEPTION 'You can have up to 3 active INR deposit orders at a time.';
  END IF;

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

DROP FUNCTION IF EXISTS public.get_active_deposit_order();
CREATE OR REPLACE FUNCTION public.get_active_deposit_order()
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
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT d.order_no, d.amount, p.payee_name, p.upi_id, p.id,
    d.payer_wallet, d.payer_account, d.created_at, d.expires_at
  FROM public.deposits AS d
  JOIN public.payin_accounts AS p ON p.id = d.receiver_account_id
  WHERE d.user_id = auth.uid()
    AND d.payment_method = 'upi'
    AND d.status = 'pending'
    AND d.proof_path = ''
    AND d.expires_at > now()
  ORDER BY d.created_at DESC
$$;

REVOKE ALL ON FUNCTION public.get_active_deposit_order() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_active_deposit_order() TO authenticated;

CREATE OR REPLACE FUNCTION public.cancel_deposit_order(_order_no text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  uid uuid := auth.uid();
BEGIN
  IF uid IS NULL THEN
    RAISE EXCEPTION 'Sign in to continue.';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtext(uid::text));

  UPDATE public.deposits
  SET status = 'cancelled',
      cancelled_at = now()
  WHERE order_no = _order_no
    AND user_id = uid
    AND payment_method = 'upi'
    AND status = 'pending'
    AND proof_path = ''
    AND expires_at > now();
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Order cannot be cancelled because it expired or payment proof was submitted.';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.cancel_deposit_order(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cancel_deposit_order(text) TO authenticated;

CREATE OR REPLACE FUNCTION public.expire_deposit_order(_order_no text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  uid uuid := auth.uid();
BEGIN
  IF uid IS NULL THEN
    RAISE EXCEPTION 'Sign in to continue.';
  END IF;

  UPDATE public.deposits
  SET status = 'expired'
  WHERE order_no = _order_no
    AND user_id = uid
    AND payment_method IN ('upi', 'usdt')
    AND status = 'pending'
    AND coalesce(proof_path, '') = ''
    AND expires_at <= now();
END;
$$;

REVOKE ALL ON FUNCTION public.expire_deposit_order(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.expire_deposit_order(text) TO authenticated;

CREATE OR REPLACE FUNCTION public.expire_stale_deposit_orders()
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF NOT public.has_role(auth.uid(), 'admin') THEN
    RAISE EXCEPTION 'Forbidden';
  END IF;

  UPDATE public.deposits
  SET status = 'expired'
  WHERE payment_method IN ('upi', 'usdt')
    AND status = 'pending'
    AND coalesce(proof_path, '') = ''
    AND expires_at <= now();
END;
$$;

REVOKE ALL ON FUNCTION public.expire_stale_deposit_orders() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.expire_stale_deposit_orders() TO authenticated;

DROP FUNCTION IF EXISTS public.create_usdt_order(numeric, text);

CREATE FUNCTION public.create_usdt_order(_amount numeric, _network text)
RETURNS TABLE (
  order_no text,
  order_amount text,
  inr_value text,
  order_network text,
  order_address text,
  order_created_at timestamptz,
  order_expires_at timestamptz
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
  SELECT min_usdt_deposit, max_usdt_deposit, inr_per_usdt
  INTO minimum_amount, maximum_amount, exchange_rate
  FROM public.usdt_deposit_settings
  WHERE id = true;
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
  END
  INTO receiving_address
  FROM public.platform_settings
  WHERE id = true;
  IF coalesce(receiving_address, '') = '' THEN
    RAISE EXCEPTION 'The receiving address for this network is not configured.';
  END IF;
  IF _amount <= 0 THEN
    RAISE EXCEPTION 'Enter a positive USDT amount.';
  END IF;

  order_number := 'U' || to_char(now() AT TIME ZONE 'UTC', 'YYYYMMDDHH24MISS')
    || lpad(floor(random() * 1000000)::text, 6, '0');
  inr_amount := round(_amount * exchange_rate, 2);
  new_expires_at := now() + interval '15 minutes';

  INSERT INTO public.deposits (
    user_id, amount, status, utr, proof_path, payment_method, network, receiver_address, expires_at
  )
  VALUES (
    uid, inr_amount, 'pending', order_number, '', 'usdt', _network, receiving_address, new_expires_at
  );

  RETURN QUERY SELECT
    order_number, _amount::text, inr_amount::text, _network,
    receiving_address, now(), new_expires_at;
END;
$$;

REVOKE ALL ON FUNCTION public.create_usdt_order(numeric, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_usdt_order(numeric, text) TO authenticated;

DROP FUNCTION IF EXISTS public.submit_deposit_proof(text, text, text);
CREATE OR REPLACE FUNCTION public.submit_deposit_proof(
  _order_no text,
  _txid text,
  _proof_path text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  uid uuid := auth.uid();
BEGIN
  IF uid IS NULL THEN
    RAISE EXCEPTION 'Sign in to continue.';
  END IF;
  IF _txid IS NULL OR length(btrim(_txid)) < 10 OR length(_txid) > 120 THEN
    RAISE EXCEPTION 'Enter a valid transaction hash (TxID).';
  END IF;
  IF _proof_path IS NULL OR _proof_path NOT LIKE uid::text || '/%' THEN
    RAISE EXCEPTION 'Upload a valid payment screenshot.';
  END IF;

  UPDATE public.deposits
  SET txid = btrim(_txid), proof_path = _proof_path
  WHERE utr = _order_no
    AND user_id = uid
    AND status = 'pending'
    AND payment_method = 'usdt'
    AND coalesce(proof_path, '') = ''
    AND expires_at > now();
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Order expired, not found, or already reviewed.';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.submit_deposit_proof(text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_deposit_proof(text, text, text) TO authenticated;

NOTIFY pgrst, 'reload schema';
