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
  IF _amount IS NULL OR _amount < 100 OR _amount > 100000 THEN
    RAISE EXCEPTION 'Enter a USDT amount between 100 and 100000 (about ₹11,100 to ₹1,11,00,000).';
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

DROP FUNCTION IF EXISTS public.create_deposit_order(numeric);
CREATE OR REPLACE FUNCTION public.create_deposit_order(_amount numeric)
RETURNS TABLE (order_upi_id text, order_payee_name text, order_receiver_id uuid)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  uid uuid := auth.uid();
  rec public.payin_accounts%rowtype;
BEGIN
  IF uid IS NULL THEN
    RAISE EXCEPTION 'Sign in to create an order';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = uid) THEN
    RAISE EXCEPTION 'Account validation failed. Order blocked.';
  END IF;
  IF _amount IS NULL OR _amount < 100 OR _amount > 100000 THEN
    RAISE EXCEPTION 'Order amount must be between 100 and 100000';
  END IF;
  SELECT * INTO rec FROM public.payin_accounts
  WHERE is_active = true ORDER BY random() LIMIT 1;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'No payment receiver is available right now. Order blocked.';
  END IF;
  RETURN QUERY SELECT rec.upi_id, rec.payee_name, rec.id;
END;
$function$;

GRANT EXECUTE ON FUNCTION public.create_deposit_order(numeric) TO authenticated;
GRANT EXECUTE ON FUNCTION public.create_deposit_order(numeric) TO service_role;
