ALTER TABLE public.deposits
  ADD COLUMN IF NOT EXISTS order_no text,
  ADD COLUMN IF NOT EXISTS expires_at timestamptz,
  ADD COLUMN IF NOT EXISTS payer_wallet text,
  ADD COLUMN IF NOT EXISTS payer_account text;

CREATE UNIQUE INDEX IF NOT EXISTS deposits_order_no_key
  ON public.deposits (order_no)
  WHERE order_no IS NOT NULL;

ALTER TABLE public.deposits
  DROP CONSTRAINT IF EXISTS deposits_status_check;

ALTER TABLE public.deposits
  ADD CONSTRAINT deposits_status_check
  CHECK (status IN ('pending', 'approved', 'rejected', 'cancelled', 'expired'));

REVOKE INSERT ON TABLE public.deposits FROM authenticated;

DROP FUNCTION IF EXISTS public.create_deposit_order(numeric);

CREATE FUNCTION public.create_deposit_order(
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
  new_order_no text;
  new_expires_at timestamptz;
BEGIN
  IF uid IS NULL THEN
    RAISE EXCEPTION 'Sign in to create an order.';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = uid) THEN
    RAISE EXCEPTION 'Account validation failed. Order blocked.';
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
     OR _amount < 300
     OR _amount > 10000
     OR _amount <> trunc(_amount) THEN
    RAISE EXCEPTION 'INR deposit amount must be a whole amount between 300 and 10000.';
  END IF;
  IF _payer_wallet IS NULL
     OR _payer_wallet NOT IN ('Freecharge', 'Mobikwik', 'Paytm', 'MoneyView') THEN
    RAISE EXCEPTION 'Select a valid payment wallet.';
  END IF;
  IF _payer_account IS NULL
     OR length(btrim(_payer_account)) < 6
     OR length(_payer_account) > 100
     OR btrim(_payer_account) !~ '^[A-Za-z0-9._+@ -]+$' THEN
    RAISE EXCEPTION 'Enter a valid account number or UPI ID.';
  END IF;

  SELECT * INTO receiver
  FROM public.payin_accounts
  WHERE is_active = true
  ORDER BY random()
  LIMIT 1;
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
    receiver.id, new_order_no, new_expires_at, _payer_wallet, btrim(_payer_account)
  );

  RETURN QUERY SELECT
    new_order_no, _amount, receiver.payee_name, receiver.upi_id, receiver.id,
    _payer_wallet, btrim(_payer_account), now(), new_expires_at;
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
  LIMIT 1
$$;

REVOKE ALL ON FUNCTION public.get_active_deposit_order() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_active_deposit_order() TO authenticated;

CREATE OR REPLACE FUNCTION public.submit_inr_deposit_proof(
  _order_no text,
  _utr text,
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
  IF _utr IS NULL OR btrim(_utr) !~ '^[A-Za-z0-9-]{6,50}$' THEN
    RAISE EXCEPTION 'Enter a valid UTR / reference (6–50 letters or numbers).';
  END IF;
  IF _proof_path IS NULL OR _proof_path NOT LIKE uid::text || '/%' THEN
    RAISE EXCEPTION 'Upload a valid payment screenshot.';
  END IF;

  UPDATE public.deposits
  SET utr = btrim(_utr), proof_path = _proof_path
  WHERE order_no = _order_no
    AND user_id = uid
    AND payment_method = 'upi'
    AND status = 'pending'
    AND expires_at > now()
    AND proof_path = '';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Order expired, cancelled, or already submitted.';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.submit_inr_deposit_proof(text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_inr_deposit_proof(text, text, text) TO authenticated;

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
  UPDATE public.deposits
  SET status = 'cancelled'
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
    AND payment_method = 'upi'
    AND status = 'pending'
    AND proof_path = ''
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
  WHERE payment_method = 'upi'
    AND status = 'pending'
    AND proof_path = ''
    AND expires_at <= now();
END;
$$;

REVOKE ALL ON FUNCTION public.expire_stale_deposit_orders() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.expire_stale_deposit_orders() TO authenticated;

CREATE OR REPLACE FUNCTION public.review_deposit(_id uuid, _approve boolean)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  d public.deposits%rowtype;
BEGIN
  IF NOT public.has_role(auth.uid(), 'admin') THEN
    RAISE EXCEPTION 'Forbidden';
  END IF;
  SELECT * INTO d FROM public.deposits WHERE id = _id AND status = 'pending' FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Request not found or already reviewed.';
  END IF;
  IF coalesce(d.proof_path, '') = '' THEN
    RAISE EXCEPTION 'Payment proof has not been submitted.';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtext(d.user_id::text));
  UPDATE public.deposits
  SET status = CASE WHEN _approve THEN 'approved' ELSE 'rejected' END,
      reviewed_at = now(),
      extra_bonus = CASE
        WHEN _approve AND d.amount >= 500 AND NOT EXISTS (
          SELECT 1 FROM public.deposits AS prior
          WHERE prior.user_id = d.user_id
            AND prior.status = 'approved'
            AND prior.id <> d.id
        ) THEN 200
        ELSE 0
      END
  WHERE id = _id;
END;
$$;

REVOKE ALL ON FUNCTION public.review_deposit(uuid, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.review_deposit(uuid, boolean) TO authenticated;

NOTIFY pgrst, 'reload schema';
