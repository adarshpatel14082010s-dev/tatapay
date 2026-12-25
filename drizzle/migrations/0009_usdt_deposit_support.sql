ALTER TABLE public.deposits ADD COLUMN IF NOT EXISTS payment_method text NOT NULL DEFAULT 'upi';
ALTER TABLE public.deposits ADD COLUMN IF NOT EXISTS network text;
ALTER TABLE public.deposits ADD COLUMN IF NOT EXISTS txid text;
COMMENT ON COLUMN public.deposits.payment_method IS 'Deposit channel: upi (default) or usdt';
COMMENT ON COLUMN public.deposits.network IS 'For USDT deposits: trc20 or bsc20; null for UPI deposits';
COMMENT ON COLUMN public.deposits.txid IS 'Crypto transaction hash submitted as proof for USDT deposits';

DROP FUNCTION IF EXISTS public.create_usdt_order(numeric, text);
CREATE OR REPLACE FUNCTION public.create_usdt_order(_amount numeric, _network text)
RETURNS TABLE (order_no text, order_amount numeric, inr_value numeric, order_network text, order_created_at timestamptz)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  _user uuid := auth.uid();
  _no text;
  _inr numeric;
BEGIN
  IF _user IS NULL THEN
    RAISE EXCEPTION 'Sign in to continue.';
  END IF;
  IF _amount IS NULL OR _amount < 10 OR _amount > 5000 THEN
    RAISE EXCEPTION 'Enter a USDT amount between 10 and 5000.';
  END IF;
  IF _network NOT IN ('trc20','bsc20') THEN
    RAISE EXCEPTION 'Select a valid chain type.';
  END IF;
  _no := 'U' || to_char(now() AT TIME ZONE 'UTC', 'YYYYMMDDHH24MISS') || lpad(floor(random()*1000000)::text, 6, '0');
  _inr := round(_amount * 111, 2);
  INSERT INTO public.deposits (user_id, amount, status, utr, proof_path, payment_method, network)
  VALUES (_user, _inr, 'pending', _no, '', 'usdt', _network);
  RETURN QUERY SELECT _no, _amount, _inr, _network, now();
END $$;

REVOKE ALL ON FUNCTION public.create_usdt_order(numeric, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.create_usdt_order(numeric, text) FROM anon;
GRANT EXECUTE ON FUNCTION public.create_usdt_order(numeric, text) TO authenticated;

CREATE OR REPLACE FUNCTION public.submit_deposit_proof(_order_no text, _txid text, _proof_path text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  _user uuid := auth.uid();
BEGIN
  IF _user IS NULL THEN
    RAISE EXCEPTION 'Sign in to continue.';
  END IF;
  IF _txid IS NULL OR length(btrim(_txid)) < 10 OR length(_txid) > 120 THEN
    RAISE EXCEPTION 'Enter a valid transaction hash (TxID).';
  END IF;
  IF _proof_path IS NULL OR length(_proof_path) = 0 THEN
    RAISE EXCEPTION 'Upload the payment screenshot.';
  END IF;
  UPDATE public.deposits
  SET txid = btrim(_txid), proof_path = _proof_path
  WHERE utr = _order_no AND user_id = _user AND status = 'pending' AND payment_method = 'usdt';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Order not found or already reviewed.';
  END IF;
END $$;

REVOKE ALL ON FUNCTION public.submit_deposit_proof(text, text, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.submit_deposit_proof(text, text, text) FROM anon;
GRANT EXECUTE ON FUNCTION public.submit_deposit_proof(text, text, text) TO authenticated;
