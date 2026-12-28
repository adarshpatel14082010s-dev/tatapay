-- TataPay fresh-database setup batch, continued after Drizzle migrations 0000, 0001, and 0002.
-- Run this once in the matching new Supabase project after those three migrations succeeded.
-- This creates schema and seeds configured defaults; it does not restore users or transaction data.
-- Review any payment receiver/default settings before accepting real payments.
-- Source migration: drizzle/migrations/0003_review_deposit_bonus.sql
CREATE OR REPLACE FUNCTION public.review_deposit(_id uuid, _approve boolean)
 RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
begin
  if not public.has_role(auth.uid(),'admin') then raise exception 'Forbidden'; end if;
  update public.deposits set status = case when _approve then 'approved' else 'rejected' end,
    bonus = case when _approve then round(amount * 0.042, 2) else 0 end,
    reviewed_at = now() where id = _id and status = 'pending';
end $function$;
CREATE POLICY "Admins read all profiles" ON public.profiles FOR SELECT TO authenticated USING (public.has_role(auth.uid(),'admin'));

-- Source migration: drizzle/migrations/0004_review_deposit_fix.sql
CREATE OR REPLACE FUNCTION public.review_deposit(_id uuid, _approve boolean)
 RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
begin
  if not public.has_role(auth.uid(),'admin') then raise exception 'Forbidden'; end if;
  update public.deposits set status = case when _approve then 'approved' else 'rejected' end, reviewed_at = now() where id = _id and status = 'pending';
end $function$;

-- Source migration: drizzle/migrations/0005_withdrawals.sql
CREATE TABLE public.withdrawals (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 user_id uuid NOT NULL,
 amount numeric NOT NULL CHECK (amount > 0),
 method text NOT NULL,
 account text NOT NULL,
 status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','approved','rejected')),
 created_at timestamptz NOT NULL DEFAULT now(),
 reviewed_at timestamptz
);
GRANT SELECT ON public.withdrawals TO authenticated;
GRANT ALL ON public.withdrawals TO service_role;
ALTER TABLE public.withdrawals ENABLE ROW LEVEL SECURITY;
CREATE POLICY "own withdrawals" ON public.withdrawals FOR SELECT TO authenticated USING (user_id = auth.uid() OR public.has_role(auth.uid(),'admin'));

CREATE OR REPLACE FUNCTION public.request_withdrawal(_amount numeric, _method text, _account text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE bal numeric; nid uuid;
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Not signed in'; END IF;
 IF _amount IS NULL OR _amount <= 0 THEN RAISE EXCEPTION 'Invalid amount'; END IF;
 IF length(trim(coalesce(_account,''))) < 3 OR length(_account) > 100 THEN RAISE EXCEPTION 'Invalid account'; END IF;
 PERFORM pg_advisory_xact_lock(hashtext(auth.uid()::text));
 SELECT coalesce((SELECT sum(amount + coalesce(bonus,0)) FROM deposits WHERE user_id=auth.uid() AND status='approved'),0)
      - coalesce((SELECT sum(amount) FROM withdrawals WHERE user_id=auth.uid() AND status<>'rejected'),0) INTO bal;
 IF _amount > bal THEN RAISE EXCEPTION 'Insufficient balance'; END IF;
 INSERT INTO withdrawals(user_id,amount,method,account) VALUES (auth.uid(),_amount,left(_method,30),trim(_account)) RETURNING id INTO nid;
 RETURN nid;
END $$;
REVOKE ALL ON FUNCTION public.request_withdrawal(numeric,text,text) FROM public, anon;
GRANT EXECUTE ON FUNCTION public.request_withdrawal(numeric,text,text) TO authenticated;

-- Source migration: drizzle/migrations/0006_review_withdrawal.sql
CREATE OR REPLACE FUNCTION public.review_withdrawal(_id uuid, _approve boolean)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
BEGIN
 IF NOT public.has_role(auth.uid(),'admin') THEN RAISE EXCEPTION 'Not authorized'; END IF;
 UPDATE withdrawals SET status = CASE WHEN _approve THEN 'approved' ELSE 'rejected' END, reviewed_at = now()
 WHERE id = _id AND status = 'pending';
 IF NOT FOUND THEN RAISE EXCEPTION 'Request not found or already reviewed'; END IF;
END $$;
REVOKE ALL ON FUNCTION public.review_withdrawal(uuid,boolean) FROM public, anon;
GRANT EXECUTE ON FUNCTION public.review_withdrawal(uuid,boolean) TO authenticated;

-- Source migration: drizzle/migrations/0007_first_deposit_and_signup_bonus.sql
ALTER TABLE public.deposits ADD COLUMN IF NOT EXISTS extra_bonus numeric NOT NULL DEFAULT 0;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS signup_bonus numeric NOT NULL DEFAULT 70;

CREATE OR REPLACE FUNCTION public.review_deposit(_id uuid, _approve boolean)
 RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
declare d public.deposits%rowtype;
begin
  if not public.has_role(auth.uid(),'admin') then raise exception 'Forbidden'; end if;
  select * into d from public.deposits where id = _id and status = 'pending' for update;
  if not found then return; end if;
  perform pg_advisory_xact_lock(hashtext(d.user_id::text));
  update public.deposits set status = case when _approve then 'approved' else 'rejected' end, reviewed_at = now(),
    extra_bonus = case when _approve and d.amount >= 500 and not exists (
      select 1 from public.deposits x where x.user_id = d.user_id and x.status = 'approved') then 200 else 0 end
  where id = _id;
end $function$;

CREATE OR REPLACE FUNCTION public.request_withdrawal(_amount numeric, _method text, _account text)
 RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
DECLARE bal numeric; nid uuid;
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Not signed in'; END IF;
 IF _amount IS NULL OR _amount <= 0 THEN RAISE EXCEPTION 'Invalid amount'; END IF;
 IF length(trim(coalesce(_account,''))) < 3 OR length(_account) > 100 THEN RAISE EXCEPTION 'Invalid account'; END IF;
 PERFORM pg_advisory_xact_lock(hashtext(auth.uid()::text));
 SELECT coalesce((SELECT sum(amount + coalesce(bonus,0) + extra_bonus) FROM deposits WHERE user_id=auth.uid() AND status='approved'),0)
      + coalesce((SELECT signup_bonus FROM profiles WHERE id=auth.uid()),0)
      - coalesce((SELECT sum(amount) FROM withdrawals WHERE user_id=auth.uid() AND status<>'rejected'),0) INTO bal;
 IF _amount > bal THEN RAISE EXCEPTION 'Insufficient balance'; END IF;
 INSERT INTO withdrawals(user_id,amount,method,account) VALUES (auth.uid(),_amount,left(_method,30),trim(_account)) RETURNING id INTO nid;
 RETURN nid;
END $function$;

-- Source migration: drizzle/migrations/0008_p2p_payin_accounts.sql
CREATE TABLE public.payin_accounts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  upi_id text NOT NULL UNIQUE,
  payee_name text NOT NULL,
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now()
);

GRANT SELECT ON public.payin_accounts TO authenticated;
GRANT ALL ON public.payin_accounts TO service_role;

ALTER TABLE public.payin_accounts ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Signed-in users read active payin accounts"
  ON public.payin_accounts FOR SELECT TO authenticated
  USING (is_active = true OR public.has_role(auth.uid(), 'admin'::app_role));

CREATE POLICY "Admins manage payin accounts"
  ON public.payin_accounts FOR ALL TO authenticated
  USING (public.has_role(auth.uid(), 'admin'::app_role))
  WITH CHECK (public.has_role(auth.uid(), 'admin'::app_role));

-- Seed the payment receiver the app already uses, so orders keep working
INSERT INTO public.payin_accounts (upi_id, payee_name)
VALUES ('BHARATPE2B0U0L7W9O64622@unitype', 'TataPay Payments');

-- Record which receiver each deposit order pointed at
ALTER TABLE public.deposits ADD COLUMN receiver_account_id uuid REFERENCES public.payin_accounts(id);

-- Server-side order creation with pre-order validation and P2P receiver routing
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
  IF _amount IS NULL OR _amount < 100 OR _amount > 10000 THEN
    RAISE EXCEPTION 'Order amount must be between 100 and 10000';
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

-- Source migration: drizzle/migrations/0009_usdt_deposit_support.sql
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

-- Source migration: drizzle/migrations/0010_usdt_order_limits.sql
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
  IF _amount IS NULL OR _amount < 1 OR _amount > 90 THEN
    RAISE EXCEPTION 'Enter a USDT amount between 1 and 90 (about ₹111 to ₹9,990).';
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

-- Source migration: drizzle/migrations/0011_deposit_limits.sql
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

-- Source migration: drizzle/migrations/0012_usdt_exchange_rate.sql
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
    RAISE EXCEPTION 'Enter a USDT amount between 100 and 100000 (about ₹11,500 to ₹1,15,00,000).';
  END IF;
  IF _network NOT IN ('trc20','bsc20') THEN
    RAISE EXCEPTION 'Select a valid chain type.';
  END IF;
  _no := 'U' || to_char(now() AT TIME ZONE 'UTC', 'YYYYMMDDHH24MISS') || lpad(floor(random()*1000000)::text, 6, '0');
  _inr := round(_amount * 115, 2);
  INSERT INTO public.deposits (user_id, amount, status, utr, proof_path, payment_method, network)
  VALUES (_user, _inr, 'pending', _no, '', 'usdt', _network);
  RETURN QUERY SELECT _no, _amount, _inr, _network, now();
END $$;

REVOKE ALL ON FUNCTION public.create_usdt_order(numeric, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.create_usdt_order(numeric, text) FROM anon;
GRANT EXECUTE ON FUNCTION public.create_usdt_order(numeric, text) TO authenticated;

-- Source migration: drizzle/migrations/0013_inr_deposit_limits.sql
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
  IF _amount IS NULL OR _amount < 300 OR _amount > 10000 THEN
    RAISE EXCEPTION 'INR deposit amount must be between 300 and 10000';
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

-- Source migration: drizzle/migrations/0014_usdt_order_limits.sql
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
    RAISE EXCEPTION 'Enter a USDT amount between 100 and 100000 (about ₹11,500 to ₹1,15,00,000).';
  END IF;
  IF _network NOT IN ('trc20','bsc20') THEN
    RAISE EXCEPTION 'Select a valid chain type.';
  END IF;
  _no := 'U' || to_char(now() AT TIME ZONE 'UTC', 'YYYYMMDDHH24MISS') || lpad(floor(random()*1000000)::text, 6, '0');
  _inr := round(_amount * 115, 2);
  INSERT INTO public.deposits (user_id, amount, status, utr, proof_path, payment_method, network)
  VALUES (_user, _inr, 'pending', _no, '', 'usdt', _network);
  RETURN QUERY SELECT _no, _amount, _inr, _network, now();
END $$;

REVOKE ALL ON FUNCTION public.create_usdt_order(numeric, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.create_usdt_order(numeric, text) FROM anon;
GRANT EXECUTE ON FUNCTION public.create_usdt_order(numeric, text) TO authenticated;

-- Source migration: drizzle/migrations/0015_usdt_deposit_settings.sql
ALTER TABLE public.deposits
  DROP CONSTRAINT IF EXISTS deposits_amount_check;

ALTER TABLE public.deposits
  ADD CONSTRAINT deposits_amount_check
  CHECK (
    (payment_method = 'usdt' AND amount >= 100)
    OR (payment_method <> 'usdt' AND amount BETWEEN 100 AND 10000)
  );

DROP POLICY IF EXISTS "Users create own pending deposits" ON public.deposits;
CREATE POLICY "Users create own pending deposits"
  ON public.deposits
  FOR INSERT
  TO authenticated
  WITH CHECK (
    auth.uid() = user_id
    AND status = 'pending'
    AND reviewed_at IS NULL
    AND payment_method <> 'usdt'
    AND amount BETWEEN 300 AND 10000
  );

CREATE TABLE IF NOT EXISTS public.usdt_deposit_settings (
  id boolean PRIMARY KEY DEFAULT true CHECK (id),
  min_usdt_deposit numeric NOT NULL CHECK (min_usdt_deposit > 0 AND min_usdt_deposit = trunc(min_usdt_deposit)),
  max_usdt_deposit numeric NOT NULL CHECK (max_usdt_deposit >= min_usdt_deposit AND max_usdt_deposit = trunc(max_usdt_deposit)),
  inr_per_usdt numeric NOT NULL CHECK (inr_per_usdt > 0),
  bonus_rate numeric NOT NULL CHECK (bonus_rate >= 0 AND bonus_rate < 1)
);

INSERT INTO public.usdt_deposit_settings (id, min_usdt_deposit, max_usdt_deposit, inr_per_usdt, bonus_rate)
VALUES (true, 100, 100000, 115, 0.042)
ON CONFLICT (id) DO UPDATE
SET min_usdt_deposit = EXCLUDED.min_usdt_deposit,
    max_usdt_deposit = EXCLUDED.max_usdt_deposit,
    inr_per_usdt = EXCLUDED.inr_per_usdt,
    bonus_rate = EXCLUDED.bonus_rate;

REVOKE ALL ON TABLE public.usdt_deposit_settings FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.get_usdt_deposit_settings()
RETURNS TABLE (min_usdt_deposit text, max_usdt_deposit text, inr_per_usdt text, bonus_rate text)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT s.min_usdt_deposit::text, s.max_usdt_deposit::text, s.inr_per_usdt::text, s.bonus_rate::text
  FROM public.usdt_deposit_settings AS s
  WHERE s.id = true
$$;

REVOKE ALL ON FUNCTION public.get_usdt_deposit_settings() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_usdt_deposit_settings() TO anon, authenticated;

DROP FUNCTION IF EXISTS public.create_usdt_order(numeric, text);

CREATE FUNCTION public.create_usdt_order(_amount numeric, _network text)
RETURNS TABLE (order_no text, order_amount text, inr_value text, order_network text, order_created_at timestamptz)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  _user uuid := auth.uid();
  _no text;
  _inr numeric;
  _minimum numeric;
  _maximum numeric;
  _rate numeric;
BEGIN
  IF _user IS NULL THEN
    RAISE EXCEPTION 'Sign in to continue.';
  END IF;

  SELECT s.min_usdt_deposit, s.max_usdt_deposit, s.inr_per_usdt
  INTO _minimum, _maximum, _rate
  FROM public.usdt_deposit_settings AS s
  WHERE s.id = true;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'USDT deposit settings are unavailable.';
  END IF;

  IF _amount IS NULL
     OR _amount::text IN ('NaN', 'Infinity', '-Infinity')
     OR _amount <= 0
     OR _amount < _minimum
     OR _amount > _maximum THEN
    RAISE EXCEPTION 'Enter a USDT amount between % and % (about ₹% to ₹%).',
      to_char(_minimum, 'FM999,999,999,990'),
      to_char(_maximum, 'FM999,999,999,990'),
      to_char(round(_minimum * _rate, 2), 'FM999,999,999,990.00'),
      to_char(round(_maximum * _rate, 2), 'FM999,999,999,990.00');
  END IF;

  IF _network IS NULL OR _network NOT IN ('trc20', 'bsc20') THEN
    RAISE EXCEPTION 'Select a valid chain type.';
  END IF;

  _no := 'U' || to_char(now() AT TIME ZONE 'UTC', 'YYYYMMDDHH24MISS') || lpad(floor(random() * 1000000)::text, 6, '0');
  _inr := round(_amount * _rate, 2);

  INSERT INTO public.deposits (user_id, amount, status, utr, proof_path, payment_method, network)
  VALUES (_user, _inr, 'pending', _no, '', 'usdt', _network);

  RETURN QUERY SELECT _no, _amount::text, _inr::text, _network, now();
END $$;

REVOKE ALL ON FUNCTION public.create_usdt_order(numeric, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.create_usdt_order(numeric, text) FROM anon;
GRANT EXECUTE ON FUNCTION public.create_usdt_order(numeric, text) TO authenticated;

NOTIFY pgrst, 'reload schema';

-- Source migration: drizzle/migrations/0016_set_usdt_rate_to_115.sql
UPDATE public.usdt_deposit_settings
SET inr_per_usdt = 115
WHERE id = true;

-- Source migration: supabase/migrations/20261108164100_fix_usdt_order_limits.sql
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
    RAISE EXCEPTION 'Enter a USDT amount between 100 and 100000 (about ₹11,500 to ₹1,15,00,000).';
  END IF;
  IF _network NOT IN ('trc20','bsc20') THEN
    RAISE EXCEPTION 'Select a valid chain type.';
  END IF;
  _no := 'U' || to_char(now() AT TIME ZONE 'UTC', 'YYYYMMDDHH24MISS') || lpad(floor(random()*1000000)::text, 6, '0');
  _inr := round(_amount * 115, 2);
  INSERT INTO public.deposits (user_id, amount, status, utr, proof_path, payment_method, network)
  VALUES (_user, _inr, 'pending', _no, '', 'usdt', _network);
  RETURN QUERY SELECT _no, _amount, _inr, _network, now();
END $$;

REVOKE ALL ON FUNCTION public.create_usdt_order(numeric, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.create_usdt_order(numeric, text) FROM anon;
GRANT EXECUTE ON FUNCTION public.create_usdt_order(numeric, text) TO authenticated;

-- Source migration: supabase/migrations/20261108222000_usdt_deposit_settings.sql
ALTER TABLE public.deposits
  DROP CONSTRAINT IF EXISTS deposits_amount_check;

ALTER TABLE public.deposits
  ADD CONSTRAINT deposits_amount_check
  CHECK (
    (payment_method = 'usdt' AND amount >= 100)
    OR (payment_method <> 'usdt' AND amount BETWEEN 100 AND 10000)
  );

DROP POLICY IF EXISTS "Users create own pending deposits" ON public.deposits;
CREATE POLICY "Users create own pending deposits"
  ON public.deposits
  FOR INSERT
  TO authenticated
  WITH CHECK (
    auth.uid() = user_id
    AND status = 'pending'
    AND reviewed_at IS NULL
    AND payment_method <> 'usdt'
    AND amount BETWEEN 300 AND 10000
  );

CREATE TABLE IF NOT EXISTS public.usdt_deposit_settings (
  id boolean PRIMARY KEY DEFAULT true CHECK (id),
  min_usdt_deposit numeric NOT NULL CHECK (min_usdt_deposit > 0 AND min_usdt_deposit = trunc(min_usdt_deposit)),
  max_usdt_deposit numeric NOT NULL CHECK (max_usdt_deposit >= min_usdt_deposit AND max_usdt_deposit = trunc(max_usdt_deposit)),
  inr_per_usdt numeric NOT NULL CHECK (inr_per_usdt > 0),
  bonus_rate numeric NOT NULL CHECK (bonus_rate >= 0 AND bonus_rate < 1)
);

INSERT INTO public.usdt_deposit_settings (id, min_usdt_deposit, max_usdt_deposit, inr_per_usdt, bonus_rate)
VALUES (true, 100, 100000, 111, 0.042)
ON CONFLICT (id) DO UPDATE
SET min_usdt_deposit = EXCLUDED.min_usdt_deposit,
    max_usdt_deposit = EXCLUDED.max_usdt_deposit,
    inr_per_usdt = EXCLUDED.inr_per_usdt,
    bonus_rate = EXCLUDED.bonus_rate;

REVOKE ALL ON TABLE public.usdt_deposit_settings FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.get_usdt_deposit_settings()
RETURNS TABLE (min_usdt_deposit text, max_usdt_deposit text, inr_per_usdt text, bonus_rate text)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT s.min_usdt_deposit::text, s.max_usdt_deposit::text, s.inr_per_usdt::text, s.bonus_rate::text
  FROM public.usdt_deposit_settings AS s
  WHERE s.id = true
$$;

REVOKE ALL ON FUNCTION public.get_usdt_deposit_settings() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_usdt_deposit_settings() TO anon, authenticated;

DROP FUNCTION IF EXISTS public.create_usdt_order(numeric, text);

CREATE FUNCTION public.create_usdt_order(_amount numeric, _network text)
RETURNS TABLE (order_no text, order_amount text, inr_value text, order_network text, order_created_at timestamptz)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  _user uuid := auth.uid();
  _no text;
  _inr numeric;
  _minimum numeric;
  _maximum numeric;
  _rate numeric;
BEGIN
  IF _user IS NULL THEN
    RAISE EXCEPTION 'Sign in to continue.';
  END IF;

  SELECT s.min_usdt_deposit, s.max_usdt_deposit, s.inr_per_usdt
  INTO _minimum, _maximum, _rate
  FROM public.usdt_deposit_settings AS s
  WHERE s.id = true;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'USDT deposit settings are unavailable.';
  END IF;

  IF _amount IS NULL
     OR _amount::text IN ('NaN', 'Infinity', '-Infinity')
     OR _amount <= 0
     OR _amount < _minimum
     OR _amount > _maximum THEN
    RAISE EXCEPTION 'Enter a USDT amount between % and % (about ₹% to ₹%).',
      to_char(_minimum, 'FM999,999,999,990'),
      to_char(_maximum, 'FM999,999,999,990'),
      to_char(round(_minimum * _rate, 2), 'FM999,999,999,990.00'),
      to_char(round(_maximum * _rate, 2), 'FM999,999,999,990.00');
  END IF;

  IF _network IS NULL OR _network NOT IN ('trc20', 'bsc20') THEN
    RAISE EXCEPTION 'Select a valid chain type.';
  END IF;

  _no := 'U' || to_char(now() AT TIME ZONE 'UTC', 'YYYYMMDDHH24MISS') || lpad(floor(random() * 1000000)::text, 6, '0');
  _inr := round(_amount * _rate, 2);

  INSERT INTO public.deposits (user_id, amount, status, utr, proof_path, payment_method, network)
  VALUES (_user, _inr, 'pending', _no, '', 'usdt', _network);

  RETURN QUERY SELECT _no, _amount::text, _inr::text, _network, now();
END $$;

REVOKE ALL ON FUNCTION public.create_usdt_order(numeric, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.create_usdt_order(numeric, text) FROM anon;
GRANT EXECUTE ON FUNCTION public.create_usdt_order(numeric, text) TO authenticated;

NOTIFY pgrst, 'reload schema';

-- Source migration: supabase/migrations/20261108230500_set_usdt_rate_to_115.sql
UPDATE public.usdt_deposit_settings
SET inr_per_usdt = 115
WHERE id = true;

-- Source migration: supabase/migrations/20261109111800_persistent_inr_deposit_orders.sql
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

-- Source migration: supabase/migrations/20261110103500_optional_inr_payer_account.sql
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

-- Source migration: supabase/migrations/20261110110000_minimum_withdrawal_100.sql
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
  bal numeric;
  nid uuid;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Not signed in';
  END IF;
  IF _amount IS NULL OR _amount::text IN ('NaN', 'Infinity', '-Infinity') OR _amount <= 0 THEN
    RAISE EXCEPTION 'Invalid amount';
  END IF;
  IF _amount < 100 THEN
    RAISE EXCEPTION 'Minimum withdrawal amount is 100.';
  END IF;
  IF length(trim(coalesce(_account, ''))) < 3 OR length(_account) > 100 THEN
    RAISE EXCEPTION 'Invalid account';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtext(auth.uid()::text));
  SELECT coalesce((
    SELECT sum(amount + coalesce(bonus, 0) + extra_bonus)
    FROM public.deposits
    WHERE user_id = auth.uid() AND status = 'approved'
  ), 0)
  + coalesce((
    SELECT signup_bonus FROM public.profiles WHERE id = auth.uid()
  ), 0)
  - coalesce((
    SELECT sum(amount) FROM public.withdrawals
    WHERE user_id = auth.uid() AND status <> 'rejected'
  ), 0)
  INTO bal;

  IF _amount > bal THEN
    RAISE EXCEPTION 'Insufficient balance';
  END IF;
  INSERT INTO public.withdrawals (user_id, amount, method, account)
  VALUES (auth.uid(), _amount, left(_method, 30), trim(_account))
  RETURNING id INTO nid;
  RETURN nid;
END;
$$;

REVOKE ALL ON FUNCTION public.request_withdrawal(numeric, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.request_withdrawal(numeric, text, text) TO authenticated;

NOTIFY pgrst, 'reload schema';

-- Source migration: supabase/migrations/20261110121700_refer_and_earn.sql
CREATE TABLE IF NOT EXISTS public.referrals (
  referee_id uuid PRIMARY KEY REFERENCES public.profiles(id) ON DELETE CASCADE,
  referrer_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  reward_amount numeric(12, 2) NOT NULL DEFAULT 50 CHECK (reward_amount = 50),
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'earned')),
  created_at timestamptz NOT NULL DEFAULT now(),
  earned_at timestamptz,
  CONSTRAINT referrals_no_self_referral CHECK (referrer_id <> referee_id)
);

CREATE INDEX IF NOT EXISTS referrals_referrer_created_at_idx
  ON public.referrals (referrer_id, created_at DESC);

ALTER TABLE public.referrals ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Users read their referrals" ON public.referrals;
CREATE POLICY "Users read their referrals"
  ON public.referrals FOR SELECT TO authenticated
  USING (referrer_id = auth.uid());

REVOKE ALL ON TABLE public.referrals FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.referrals TO authenticated;
GRANT ALL ON TABLE public.referrals TO service_role;

CREATE OR REPLACE FUNCTION public.get_my_referrals()
RETURNS TABLE (
  referee_unique_id text,
  referee_name text,
  referred_at timestamptz,
  reward_amount numeric,
  reward_status text,
  rewarded_at timestamptz
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT p.unique_id, p.name, r.created_at, r.reward_amount, r.status, r.earned_at
  FROM public.referrals AS r
  JOIN public.profiles AS p ON p.id = r.referee_id
  WHERE r.referrer_id = auth.uid()
  ORDER BY r.created_at DESC
$$;

REVOKE ALL ON FUNCTION public.get_my_referrals() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_my_referrals() TO authenticated;

CREATE OR REPLACE FUNCTION public.review_deposit(_id uuid, _approve boolean)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  d public.deposits%rowtype;
  is_first_approved_deposit boolean;
BEGIN
  IF NOT public.has_role(auth.uid(), 'admin') THEN
    RAISE EXCEPTION 'Forbidden';
  END IF;

  SELECT * INTO d
  FROM public.deposits
  WHERE id = _id AND status = 'pending'
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Request not found or already reviewed.';
  END IF;
  IF coalesce(d.proof_path, '') = '' THEN
    RAISE EXCEPTION 'Payment proof has not been submitted.';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtext(d.user_id::text));
  SELECT NOT EXISTS (
    SELECT 1
    FROM public.deposits AS prior
    WHERE prior.user_id = d.user_id
      AND prior.status = 'approved'
      AND prior.id <> d.id
  ) INTO is_first_approved_deposit;

  UPDATE public.deposits
  SET status = CASE WHEN _approve THEN 'approved' ELSE 'rejected' END,
      reviewed_at = now(),
      extra_bonus = CASE
        WHEN _approve AND is_first_approved_deposit AND d.amount >= 500 THEN 200
        ELSE 0
      END
  WHERE id = _id;

  IF _approve AND is_first_approved_deposit THEN
    UPDATE public.referrals
    SET status = 'earned',
        earned_at = coalesce(earned_at, now())
    WHERE referee_id = d.user_id
      AND status = 'pending';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.review_deposit(uuid, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.review_deposit(uuid, boolean) TO authenticated;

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
  bal numeric;
  nid uuid;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Not signed in';
  END IF;
  IF _amount IS NULL OR _amount::text IN ('NaN', 'Infinity', '-Infinity') OR _amount <= 0 THEN
    RAISE EXCEPTION 'Invalid amount';
  END IF;
  IF _amount < 100 THEN
    RAISE EXCEPTION 'Minimum withdrawal amount is 100.';
  END IF;
  IF length(trim(coalesce(_account, ''))) < 3 OR length(_account) > 100 THEN
    RAISE EXCEPTION 'Invalid account';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtext(auth.uid()::text));
  SELECT coalesce((
    SELECT sum(amount + coalesce(bonus, 0) + extra_bonus)
    FROM public.deposits
    WHERE user_id = auth.uid() AND status = 'approved'
  ), 0)
  + coalesce((
    SELECT signup_bonus FROM public.profiles WHERE id = auth.uid()
  ), 0)
  + coalesce((
    SELECT sum(reward_amount)
    FROM public.referrals
    WHERE referrer_id = auth.uid() AND status = 'earned'
  ), 0)
  - coalesce((
    SELECT sum(amount) FROM public.withdrawals
    WHERE user_id = auth.uid() AND status <> 'rejected'
  ), 0)
  INTO bal;

  IF _amount > bal THEN
    RAISE EXCEPTION 'Insufficient balance';
  END IF;
  INSERT INTO public.withdrawals (user_id, amount, method, account)
  VALUES (auth.uid(), _amount, left(_method, 30), trim(_account))
  RETURNING id INTO nid;
  RETURN nid;
END;
$$;

REVOKE ALL ON FUNCTION public.request_withdrawal(numeric, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.request_withdrawal(numeric, text, text) TO authenticated;

NOTIFY pgrst, 'reload schema';

-- Source migration: supabase/migrations/20261110125100_harden_deposit_order_access.sql
ALTER TABLE public.deposits ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE public.deposits FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.deposits TO authenticated;
GRANT ALL ON TABLE public.deposits TO service_role;

DROP POLICY IF EXISTS "Users create own pending deposits" ON public.deposits;

DO $$
BEGIN
  IF to_regclass('public.deposit_orders') IS NOT NULL THEN
    EXECUTE 'ALTER TABLE public.deposit_orders ENABLE ROW LEVEL SECURITY';
    EXECUTE 'REVOKE ALL ON TABLE public.deposit_orders FROM PUBLIC, anon, authenticated';
  END IF;
END;
$$;

NOTIFY pgrst, 'reload schema';

-- Source migration: supabase/migrations/20261110161000_inr_screenshot_only_proof.sql
DROP FUNCTION IF EXISTS public.submit_inr_deposit_proof(text, text, text);

CREATE FUNCTION public.submit_inr_deposit_proof(
  _order_no text,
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
  IF _proof_path IS NULL OR _proof_path NOT LIKE uid::text || '/%' THEN
    RAISE EXCEPTION 'Upload a valid payment screenshot.';
  END IF;

  UPDATE public.deposits
  SET proof_path = _proof_path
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

REVOKE ALL ON FUNCTION public.submit_inr_deposit_proof(text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_inr_deposit_proof(text, text) TO authenticated;

NOTIFY pgrst, 'reload schema';

-- Source migration: supabase/migrations/20261110210000_rotate_inr_payin_account_per_user.sql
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

-- Source migration: supabase/migrations/20261110212300_admin_managed_platform_settings.sql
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

-- Source migration: supabase/migrations/20261111093500_fix_platform_settings_column_ambiguity.sql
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

-- Source migration: supabase/migrations/20261111094100_add_telegram_support_contact.sql
UPDATE public.platform_settings
SET support_contact = 'https://t.me/TataPaysupport'
WHERE id = true AND btrim(support_contact) = '';

-- Source migration: supabase/migrations/20261112172200_fix_review_deposit_generated_bonus.sql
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

  SELECT * INTO d
  FROM public.deposits
  WHERE id = _id AND status = 'pending'
  FOR UPDATE;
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
          SELECT 1
          FROM public.deposits AS prior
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

-- Source migration: supabase/migrations/20261112173000_referral_deposit_percentage.sql
UPDATE public.referrals
SET reward_amount = 0
WHERE status = 'pending';

UPDATE public.platform_settings
SET referral_reward = 0
WHERE id = true;

CREATE OR REPLACE FUNCTION public.review_deposit(_id uuid, _approve boolean)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  d public.deposits%rowtype;
  is_first_approved_deposit boolean;
BEGIN
  IF NOT public.has_role(auth.uid(), 'admin') THEN
    RAISE EXCEPTION 'Forbidden';
  END IF;

  SELECT * INTO d
  FROM public.deposits
  WHERE id = _id AND status = 'pending'
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Request not found or already reviewed.';
  END IF;
  IF coalesce(d.proof_path, '') = '' THEN
    RAISE EXCEPTION 'Payment proof has not been submitted.';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtext(d.user_id::text));
  SELECT NOT EXISTS (
    SELECT 1
    FROM public.deposits AS prior
    WHERE prior.user_id = d.user_id
      AND prior.status = 'approved'
      AND prior.id <> d.id
  ) INTO is_first_approved_deposit;

  UPDATE public.deposits
  SET status = CASE WHEN _approve THEN 'approved' ELSE 'rejected' END,
      reviewed_at = now(),
      extra_bonus = CASE
        WHEN _approve AND d.amount >= 500 AND NOT EXISTS (
          SELECT 1
          FROM public.deposits AS prior
          WHERE prior.user_id = d.user_id
            AND prior.status = 'approved'
            AND prior.id <> d.id
        ) THEN 200
        ELSE 0
      END
  WHERE id = _id;

  IF _approve THEN
    -- Credit ₹50 on the first approved deposit; credit 1% on each later deposit.
    UPDATE public.referrals
    SET reward_amount = round(
          reward_amount
          + CASE
              WHEN is_first_approved_deposit THEN 50
              ELSE round(d.amount * 0.01, 2)
            END,
          2
        ),
        status = 'earned',
        earned_at = coalesce(earned_at, now())
    WHERE referee_id = d.user_id;
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.review_deposit(uuid, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.review_deposit(uuid, boolean) TO authenticated;

NOTIFY pgrst, 'reload schema';

-- Source migration: supabase/migrations/20261123150000_announce_manual_upi_withdrawals.sql
UPDATE public.platform_settings
SET announcement_active = true,
    announcement_title = 'Withdrawal update',
    announcement_body = 'Enter your correct UPI ID when requesting a withdrawal. The admin will review your request and send the payout to the UPI ID you provided. Please double-check your UPI ID before submitting.',
    updated_at = now()
WHERE id = true;

-- Source migration: supabase/migrations/20261123151600_full_balance_manual_payouts.sql
DROP FUNCTION IF EXISTS public.request_withdrawal(numeric, text, text);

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

DROP FUNCTION IF EXISTS public.review_withdrawal(uuid, boolean);

CREATE OR REPLACE FUNCTION public.review_withdrawal(
  _id uuid,
  _approve boolean,
  _amount numeric
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  reserved_amount numeric;
BEGIN
  IF NOT public.has_role(auth.uid(), 'admin') THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  IF _approve IS NULL THEN
    RAISE EXCEPTION 'Invalid review action.';
  END IF;

  SELECT amount
  INTO reserved_amount
  FROM public.withdrawals
  WHERE id = _id AND status = 'pending'
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Request not found or already reviewed';
  END IF;

  IF _approve THEN
    IF _amount IS NULL OR _amount::text IN ('NaN', 'Infinity', '-Infinity')
      OR _amount <= 0 OR round(_amount, 2) <> _amount THEN
      RAISE EXCEPTION 'Enter a valid payout amount.';
    END IF;
    IF _amount > reserved_amount THEN
      RAISE EXCEPTION 'Payout cannot exceed the reserved amount.';
    END IF;
    UPDATE public.withdrawals
    SET amount = _amount, status = 'approved', reviewed_at = now()
    WHERE id = _id AND status = 'pending';
  ELSE
    UPDATE public.withdrawals
    SET status = 'rejected', reviewed_at = now()
    WHERE id = _id AND status = 'pending';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.review_withdrawal(uuid, boolean, numeric) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.review_withdrawal(uuid, boolean, numeric) TO authenticated;

UPDATE public.platform_settings
SET announcement_active = true,
    announcement_title = 'UPI and bank withdrawal update',
    announcement_body = 'Choose UPI or bank transfer and enter your payout details. The full available balance is reserved when you submit. The admin chooses a payout amount up to the reserved amount and sends it manually. After approval, any unused amount returns to your available balance.',
    updated_at = now()
WHERE id = true;

-- Source migration: supabase/migrations/20261123152200_fix_upi_regex_bound.sql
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

-- Source migration: supabase/migrations/20261123153000_admin_wallet_credits.sql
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
    RAISE EXCEPTION 'Enter a valid TataPay user ID.';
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

-- Source migration: supabase/migrations/20261123161100_admin_today_deposit_total.sql
CREATE OR REPLACE FUNCTION public.admin_get_today_approved_deposit_total()
RETURNS numeric
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  admin_id uuid := auth.uid();
  day_start timestamptz := date_trunc(
    'day',
    now() AT TIME ZONE 'Asia/Kolkata'
  ) AT TIME ZONE 'Asia/Kolkata';
  day_end timestamptz;
  deposit_total numeric;
BEGIN
  IF admin_id IS NULL OR NOT public.has_role(admin_id, 'admin') THEN
    RAISE EXCEPTION 'Admin access required.';
  END IF;

  day_end := day_start + interval '1 day';
  SELECT coalesce(sum(d.amount), 0)
  INTO deposit_total
  FROM public.deposits AS d
  WHERE d.status = 'approved'
    AND d.reviewed_at >= day_start
    AND d.reviewed_at < day_end;

  RETURN round(deposit_total, 2);
END;
$$;

REVOKE ALL ON FUNCTION public.admin_get_today_approved_deposit_total() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_get_today_approved_deposit_total() TO authenticated;

-- Source migration: supabase/migrations/20261123162500_admin_dashboard_and_users.sql
CREATE INDEX IF NOT EXISTS deposits_approved_reviewed_at_idx
  ON public.deposits (reviewed_at)
  WHERE status = 'approved';

CREATE INDEX IF NOT EXISTS deposits_user_status_idx
  ON public.deposits (user_id, status);

CREATE INDEX IF NOT EXISTS withdrawals_user_status_idx
  ON public.withdrawals (user_id, status);

CREATE INDEX IF NOT EXISTS referrals_referrer_status_idx
  ON public.referrals (referrer_id, status);

CREATE OR REPLACE FUNCTION public.admin_get_dashboard_summary()
RETURNS TABLE(
  registered_users bigint,
  today_approved_deposit_total numeric,
  pending_deposits_count bigint,
  pending_deposits_amount numeric,
  pending_withdrawals_count bigint,
  pending_withdrawals_amount numeric,
  wallet_liability numeric
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  admin_id uuid := auth.uid();
BEGIN
  IF admin_id IS NULL OR NOT public.has_role(admin_id, 'admin') THEN
    RAISE EXCEPTION 'Admin access required.';
  END IF;

  RETURN QUERY
  SELECT
    (SELECT count(*) FROM public.profiles),
    public.admin_get_today_approved_deposit_total(),
    (SELECT count(*) FROM public.deposits AS d WHERE d.status = 'pending'),
    coalesce((SELECT sum(d.amount) FROM public.deposits AS d WHERE d.status = 'pending'), 0),
    (SELECT count(*) FROM public.withdrawals AS w WHERE w.status = 'pending'),
    coalesce((SELECT sum(w.amount) FROM public.withdrawals AS w WHERE w.status = 'pending'), 0),
    coalesce((
      SELECT sum(d.amount + coalesce(d.bonus, 0) + coalesce(d.extra_bonus, 0))
      FROM public.deposits AS d
      WHERE d.status = 'approved'
    ), 0)
    + coalesce((SELECT sum(p.signup_bonus) FROM public.profiles AS p), 0)
    + coalesce((
      SELECT sum(r.reward_amount)
      FROM public.referrals AS r
      WHERE r.status = 'earned'
    ), 0)
    + coalesce((SELECT sum(c.amount) FROM public.wallet_credits AS c), 0)
    - coalesce((
      SELECT sum(w.amount)
      FROM public.withdrawals AS w
      WHERE w.status = 'approved'
    ), 0);
END;
$$;

REVOKE ALL ON FUNCTION public.admin_get_dashboard_summary() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_get_dashboard_summary() TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_get_daily_approved_deposits(_days integer)
RETURNS TABLE(deposit_day date, total_amount numeric)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  admin_id uuid := auth.uid();
  today_ist date := (now() AT TIME ZONE 'Asia/Kolkata')::date;
BEGIN
  IF admin_id IS NULL OR NOT public.has_role(admin_id, 'admin') THEN
    RAISE EXCEPTION 'Admin access required.';
  END IF;
  IF _days IS NULL OR _days < 1 OR _days > 90 THEN
    RAISE EXCEPTION 'Choose a daily report range between 1 and 90 days.';
  END IF;

  RETURN QUERY
  SELECT
    calendar.day::date,
    coalesce(sum(d.amount), 0)::numeric
  FROM generate_series(
    (today_ist - (_days - 1))::timestamp,
    today_ist::timestamp,
    interval '1 day'
  ) AS calendar(day)
  LEFT JOIN public.deposits AS d
    ON d.status = 'approved'
    AND d.reviewed_at >= (calendar.day::date::timestamp AT TIME ZONE 'Asia/Kolkata')
    AND d.reviewed_at < ((calendar.day::date + 1)::timestamp AT TIME ZONE 'Asia/Kolkata')
  GROUP BY calendar.day
  ORDER BY calendar.day;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_get_daily_approved_deposits(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_get_daily_approved_deposits(integer) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_list_users(
  _search text,
  _limit integer,
  _offset integer
)
RETURNS TABLE(
  user_id uuid,
  unique_id text,
  phone text,
  created_at timestamptz,
  available_balance numeric
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  admin_id uuid := auth.uid();
  search_term text := lower(btrim(coalesce(_search, '')));
BEGIN
  IF admin_id IS NULL OR NOT public.has_role(admin_id, 'admin') THEN
    RAISE EXCEPTION 'Admin access required.';
  END IF;
  IF length(search_term) > 100 THEN
    RAISE EXCEPTION 'Search text must be 100 characters or fewer.';
  END IF;
  IF _limit IS NULL OR _limit < 1 OR _limit > 101 OR _offset IS NULL OR _offset < 0 OR _offset > 1000000 THEN
    RAISE EXCEPTION 'Invalid user list page.';
  END IF;

  RETURN QUERY
  WITH page AS (
    SELECT p.id, p.unique_id, p.phone, p.created_at, p.signup_bonus
    FROM public.profiles AS p
    WHERE search_term = ''
      OR strpos(lower(p.unique_id), search_term) > 0
      OR strpos(coalesce(p.phone, ''), search_term) > 0
    ORDER BY p.created_at DESC, p.id
    LIMIT _limit
    OFFSET _offset
  )
  SELECT
    p.id,
    p.unique_id,
    p.phone,
    p.created_at,
    round(
      coalesce(d.approved_total, 0)
      + p.signup_bonus
      + coalesce(r.earned_total, 0)
      + coalesce(c.credit_total, 0)
      - coalesce(w.approved_total, 0)
      - coalesce(w.pending_total, 0),
      2
    )
  FROM page AS p
  LEFT JOIN LATERAL (
    SELECT sum(d.amount + coalesce(d.bonus, 0) + coalesce(d.extra_bonus, 0)) AS approved_total
    FROM public.deposits AS d
    WHERE d.user_id = p.id AND d.status = 'approved'
  ) AS d ON true
  LEFT JOIN LATERAL (
    SELECT sum(r.reward_amount) AS earned_total
    FROM public.referrals AS r
    WHERE r.referrer_id = p.id AND r.status = 'earned'
  ) AS r ON true
  LEFT JOIN LATERAL (
    SELECT sum(c.amount) AS credit_total
    FROM public.wallet_credits AS c
    WHERE c.user_id = p.id
  ) AS c ON true
  LEFT JOIN LATERAL (
    SELECT
      sum(w.amount) FILTER (WHERE w.status = 'approved') AS approved_total,
      sum(w.amount) FILTER (WHERE w.status = 'pending') AS pending_total
    FROM public.withdrawals AS w
    WHERE w.user_id = p.id
  ) AS w ON true
  ORDER BY p.created_at DESC, p.id;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_list_users(text, integer, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_users(text, integer, integer) TO authenticated;

-- Source migration: supabase/migrations/20261123200800_first_deposit_bonus_tiers.sql
-- Empty migration; no SQL to run.

-- Source migration: supabase/migrations/20261128180000_enable_inr_deposits_from_100.sql
UPDATE public.platform_settings
SET inr_min_deposit = 100,
    updated_at = now()
WHERE id = true
  AND inr_min_deposit = 300;

-- Source migration: supabase/migrations/20261128190000_limit_repeated_unpaid_inr_orders.sql
CREATE OR REPLACE FUNCTION public.enforce_unpaid_inr_order_limit()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  unpaid_order_count integer;
  last_unpaid_order_created_at timestamptz;
BEGIN
  IF NEW.payment_method <> 'upi' OR NEW.order_no IS NULL THEN
    RETURN NEW;
  END IF;

  PERFORM pg_advisory_xact_lock(hashtext(NEW.user_id::text));

  SELECT count(*), max(recent.created_at)
  INTO unpaid_order_count, last_unpaid_order_created_at
  FROM (
    SELECT d.created_at
    FROM public.deposits AS d
    WHERE d.user_id = NEW.user_id
      AND d.payment_method = 'upi'
      AND d.order_no IS NOT NULL
      AND coalesce(d.proof_path, '') = ''
      AND (
        d.status IN ('expired', 'cancelled')
        OR (d.status = 'pending' AND d.expires_at <= now())
      )
    ORDER BY d.created_at DESC, d.id DESC
    LIMIT 6
  ) AS recent;

  IF unpaid_order_count >= 6
     AND last_unpaid_order_created_at + interval '24 hours' > now() THEN
    RAISE EXCEPTION 'Too many unpaid INR deposit orders. Try again after 24 hours.';
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.enforce_unpaid_inr_order_limit() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER enforce_unpaid_inr_order_limit_before_insert
BEFORE INSERT ON public.deposits
FOR EACH ROW
EXECUTE FUNCTION public.enforce_unpaid_inr_order_limit();

-- Source migration: supabase/migrations/20261129200000_user_aa_consents_and_p2p_transactions.sql
CREATE TABLE public.user_aa_consents (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  aa_handle text NOT NULL CHECK (char_length(btrim(aa_handle)) BETWEEN 2 AND 100),
  consent_id text NOT NULL UNIQUE CHECK (char_length(btrim(consent_id)) BETWEEN 3 AND 100),
  status text NOT NULL DEFAULT 'PENDING' CHECK (status IN ('PENDING', 'ACTIVE', 'EXPIRED', 'REVOKED')),
  expires_at timestamptz NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX user_aa_consents_user_id_idx ON public.user_aa_consents (user_id);
CREATE INDEX user_aa_consents_status_idx ON public.user_aa_consents (status);

ALTER TABLE public.user_aa_consents ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.user_aa_consents FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE ON TABLE public.user_aa_consents TO authenticated;
GRANT ALL ON TABLE public.user_aa_consents TO service_role;

CREATE POLICY "Users read own aa consents"
  ON public.user_aa_consents
  FOR SELECT
  TO authenticated
  USING (user_id = auth.uid() OR public.has_role(auth.uid(), 'admin'));

CREATE POLICY "Users create own aa consents"
  ON public.user_aa_consents
  FOR INSERT
  TO authenticated
  WITH CHECK (user_id = auth.uid() AND status = 'PENDING');

CREATE POLICY "Users update own aa consents"
  ON public.user_aa_consents
  FOR UPDATE
  TO authenticated
  USING (user_id = auth.uid())
  WITH CHECK (user_id = auth.uid());


CREATE TABLE public.p2p_transactions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  sender_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  receiver_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  expected_amount numeric(12, 2) NOT NULL CHECK (expected_amount > 0 AND expected_amount <= 10000000),
  extracted_utr text NOT NULL UNIQUE CHECK (char_length(btrim(extracted_utr)) BETWEEN 6 and 50),
  screenshot_url text NOT NULL CHECK (char_length(btrim(screenshot_url)) BETWEEN 1 and 1000),
  status text NOT NULL DEFAULT 'PENDING' CHECK (status IN ('PENDING', 'VERIFIED', 'REJECTED', 'DISPUTED')),
  verified_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT p2p_transactions_not_self_check CHECK (sender_id <> receiver_id)
);

CREATE INDEX p2p_transactions_sender_id_idx ON public.p2p_transactions (sender_id);
CREATE INDEX p2p_transactions_receiver_id_idx ON public.p2p_transactions (receiver_id);
CREATE INDEX p2p_transactions_status_idx ON public.p2p_transactions (status);

ALTER TABLE public.p2p_transactions ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.p2p_transactions FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT ON TABLE public.p2p_transactions TO authenticated;
GRANT ALL ON TABLE public.p2p_transactions TO service_role;

CREATE POLICY "Users read own p2p transactions"
  ON public.p2p_transactions
  FOR SELECT
  TO authenticated
  USING (sender_id = auth.uid() OR receiver_id = auth.uid() OR public.has_role(auth.uid(), 'admin'));

CREATE POLICY "Users create own p2p transactions"
  ON public.p2p_transactions
  FOR INSERT
  TO authenticated
  WITH CHECK (sender_id = auth.uid() AND status = 'PENDING' AND verified_at IS NULL);

NOTIFY pgrst, 'reload schema';

-- Source migration: supabase/migrations/20261203222000_daily_deposit_bonus_claims.sql
CREATE TABLE public.daily_deposit_bonus_tiers (
  threshold_amount numeric(12, 2) PRIMARY KEY CHECK (threshold_amount > 0),
  bonus_amount numeric(12, 2) NOT NULL CHECK (bonus_amount > 0),
  CONSTRAINT daily_deposit_bonus_tiers_allowed_values CHECK (
    (threshold_amount = 5000 AND bonus_amount = 35)
    OR (threshold_amount = 10000 AND bonus_amount = 55)
    OR (threshold_amount = 30000 AND bonus_amount = 138)
    OR (threshold_amount = 50000 AND bonus_amount = 200)
    OR (threshold_amount = 100000 AND bonus_amount = 368)
  )
);

INSERT INTO public.daily_deposit_bonus_tiers (threshold_amount, bonus_amount)
VALUES (5000, 35), (10000, 55), (30000, 138), (50000, 200), (100000, 368);

ALTER TABLE public.daily_deposit_bonus_tiers ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.daily_deposit_bonus_tiers FROM PUBLIC;
GRANT SELECT ON TABLE public.daily_deposit_bonus_tiers TO anon, authenticated;

CREATE POLICY "Anyone can read daily deposit bonus tiers"
  ON public.daily_deposit_bonus_tiers
  FOR SELECT
  TO anon, authenticated
  USING (true);

CREATE TABLE public.daily_deposit_bonus_claims (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  deposit_day date NOT NULL,
  approved_deposit_total numeric(12, 2) NOT NULL CHECK (approved_deposit_total >= 5000),
  threshold_amount numeric(12, 2) NOT NULL,
  bonus_amount numeric(12, 2) NOT NULL,
  wallet_credit_id uuid NOT NULL UNIQUE REFERENCES public.wallet_credits(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT daily_deposit_bonus_claims_user_day_unique UNIQUE (user_id, deposit_day),
  CONSTRAINT daily_deposit_bonus_claims_tier_check CHECK (
    approved_deposit_total >= threshold_amount
    AND (
      (threshold_amount = 5000 AND bonus_amount = 35)
      OR (threshold_amount = 10000 AND bonus_amount = 55)
      OR (threshold_amount = 30000 AND bonus_amount = 138)
      OR (threshold_amount = 50000 AND bonus_amount = 200)
      OR (threshold_amount = 100000 AND bonus_amount = 368)
    )
  )
);

CREATE INDEX daily_deposit_bonus_claims_user_day_idx
  ON public.daily_deposit_bonus_claims (user_id, deposit_day DESC);

ALTER TABLE public.daily_deposit_bonus_claims ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.daily_deposit_bonus_claims FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.daily_deposit_bonus_claims TO authenticated;

CREATE POLICY "Users can read their daily deposit bonus claims"
  ON public.daily_deposit_bonus_claims
  FOR SELECT
  TO authenticated
  USING (user_id = auth.uid());

CREATE OR REPLACE FUNCTION public.claim_daily_deposit_bonus(_deposit_day date)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  claimant_id uuid := auth.uid();
  day_start timestamptz;
  day_end timestamptz;
  approved_total numeric(12, 2);
  bonus_amount numeric(12, 2);
  threshold_amount numeric(12, 2);
  credit_id uuid;
BEGIN
  IF claimant_id IS NULL THEN
    RAISE EXCEPTION 'Sign in to claim a daily deposit bonus.';
  END IF;
  IF _deposit_day IS NULL OR _deposit_day >= (now() AT TIME ZONE 'Asia/Kolkata')::date THEN
    RAISE EXCEPTION 'Daily deposit bonuses can only be claimed for a completed India calendar day.';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtext(claimant_id::text));

  SELECT c.wallet_credit_id
  INTO credit_id
  FROM public.daily_deposit_bonus_claims AS c
  WHERE c.user_id = claimant_id AND c.deposit_day = _deposit_day;
  IF FOUND THEN
    RETURN credit_id;
  END IF;

  day_start := _deposit_day::timestamp AT TIME ZONE 'Asia/Kolkata';
  day_end := (_deposit_day + 1)::timestamp AT TIME ZONE 'Asia/Kolkata';

  SELECT round(coalesce(sum(d.amount), 0), 2)
  INTO approved_total
  FROM public.deposits AS d
  WHERE d.user_id = claimant_id
    AND d.status = 'approved'
    AND d.reviewed_at >= day_start
    AND d.reviewed_at < day_end;

  SELECT t.threshold_amount, t.bonus_amount
  INTO threshold_amount, bonus_amount
  FROM public.daily_deposit_bonus_tiers AS t
  WHERE approved_total >= t.threshold_amount
  ORDER BY t.threshold_amount DESC
  LIMIT 1;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Your approved deposits for that day did not reach the minimum bonus tier.';
  END IF;

  INSERT INTO public.wallet_credits (request_id, user_id, amount, reason, created_by)
  VALUES (
    gen_random_uuid(),
    claimant_id,
    bonus_amount,
    format(
      'Daily deposit bonus for %s (approved deposits: ₹%s)',
      _deposit_day,
      to_char(approved_total, 'FM9999999990.00')
    ),
    claimant_id
  )
  RETURNING id INTO credit_id;

  INSERT INTO public.daily_deposit_bonus_claims (
    user_id,
    deposit_day,
    approved_deposit_total,
    threshold_amount,
    bonus_amount,
    wallet_credit_id
  )
  VALUES (
    claimant_id,
    _deposit_day,
    approved_total,
    threshold_amount,
    bonus_amount,
    credit_id
  );

  RETURN credit_id;
END;
$$;

REVOKE ALL ON FUNCTION public.claim_daily_deposit_bonus(date) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.claim_daily_deposit_bonus(date) TO authenticated;

NOTIFY pgrst, 'reload schema';

-- Source migration: supabase/migrations/20261203232000_daily_newbie_bonus_and_claim_window.sql
CREATE TABLE public.newbie_deposit_bonus_claims (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL UNIQUE REFERENCES public.profiles(id) ON DELETE CASCADE,
  approved_deposit_total numeric(12, 2) NOT NULL CHECK (approved_deposit_total >= 50000),
  bonus_amount numeric(12, 2) NOT NULL CHECK (bonus_amount = 1000),
  wallet_credit_id uuid NOT NULL UNIQUE REFERENCES public.wallet_credits(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.newbie_deposit_bonus_claims ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.newbie_deposit_bonus_claims FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.newbie_deposit_bonus_claims TO authenticated;

CREATE POLICY "Users can read their newbie deposit bonus claim"
  ON public.newbie_deposit_bonus_claims
  FOR SELECT
  TO authenticated
  USING (user_id = auth.uid());

CREATE OR REPLACE FUNCTION public.claim_newbie_deposit_bonus()
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  claimant_id uuid := auth.uid();
  approved_total numeric(12, 2);
  credit_id uuid;
BEGIN
  IF claimant_id IS NULL THEN
    RAISE EXCEPTION 'Sign in to claim the newbie deposit bonus.';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtext(claimant_id::text));

  SELECT c.wallet_credit_id
  INTO credit_id
  FROM public.newbie_deposit_bonus_claims AS c
  WHERE c.user_id = claimant_id;
  IF FOUND THEN
    RETURN credit_id;
  END IF;

  SELECT round(coalesce(sum(d.amount), 0), 2)
  INTO approved_total
  FROM public.deposits AS d
  WHERE d.user_id = claimant_id
    AND d.status = 'approved';

  IF approved_total < 50000 THEN
    RAISE EXCEPTION 'Your approved deposits have not reached ₹50,000 yet.';
  END IF;

  INSERT INTO public.wallet_credits (request_id, user_id, amount, reason, created_by)
  VALUES (
    gen_random_uuid(),
    claimant_id,
    1000,
    format(
      'Newbie deposit task bonus (approved deposits: ₹%s)',
      to_char(approved_total, 'FM9999999990.00')
    ),
    claimant_id
  )
  RETURNING id INTO credit_id;

  INSERT INTO public.newbie_deposit_bonus_claims (
    user_id,
    approved_deposit_total,
    bonus_amount,
    wallet_credit_id
  )
  VALUES (claimant_id, approved_total, 1000, credit_id);

  RETURN credit_id;
END;
$$;

REVOKE ALL ON FUNCTION public.claim_newbie_deposit_bonus() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.claim_newbie_deposit_bonus() TO authenticated;

CREATE OR REPLACE FUNCTION public.claim_daily_deposit_bonus(_deposit_day date)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  claimant_id uuid := auth.uid();
  day_start timestamptz;
  day_end timestamptz;
  approved_total numeric(12, 2);
  bonus_amount numeric(12, 2);
  threshold_amount numeric(12, 2);
  credit_id uuid;
BEGIN
  IF claimant_id IS NULL THEN
    RAISE EXCEPTION 'Sign in to claim a daily deposit bonus.';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtext(claimant_id::text));

  SELECT c.wallet_credit_id
  INTO credit_id
  FROM public.daily_deposit_bonus_claims AS c
  WHERE c.user_id = claimant_id AND c.deposit_day = _deposit_day;
  IF FOUND THEN
    RETURN credit_id;
  END IF;

  IF _deposit_day IS NULL
    OR _deposit_day <> ((now() AT TIME ZONE 'Asia/Kolkata')::date - 1) THEN
    RAISE EXCEPTION 'Only yesterday''s daily deposit bonus can be claimed.';
  END IF;

  day_start := _deposit_day::timestamp AT TIME ZONE 'Asia/Kolkata';
  day_end := (_deposit_day + 1)::timestamp AT TIME ZONE 'Asia/Kolkata';

  SELECT round(coalesce(sum(d.amount), 0), 2)
  INTO approved_total
  FROM public.deposits AS d
  WHERE d.user_id = claimant_id
    AND d.status = 'approved'
    AND d.reviewed_at >= day_start
    AND d.reviewed_at < day_end;

  SELECT t.threshold_amount, t.bonus_amount
  INTO threshold_amount, bonus_amount
  FROM public.daily_deposit_bonus_tiers AS t
  WHERE approved_total >= t.threshold_amount
  ORDER BY t.threshold_amount DESC
  LIMIT 1;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Your approved deposits for that day did not reach the minimum bonus tier.';
  END IF;

  INSERT INTO public.wallet_credits (request_id, user_id, amount, reason, created_by)
  VALUES (
    gen_random_uuid(),
    claimant_id,
    bonus_amount,
    format(
      'Daily deposit bonus for %s (approved deposits: ₹%s)',
      _deposit_day,
      to_char(approved_total, 'FM9999999990.00')
    ),
    claimant_id
  )
  RETURNING id INTO credit_id;

  INSERT INTO public.daily_deposit_bonus_claims (
    user_id,
    deposit_day,
    approved_deposit_total,
    threshold_amount,
    bonus_amount,
    wallet_credit_id
  )
  VALUES (
    claimant_id,
    _deposit_day,
    approved_total,
    threshold_amount,
    bonus_amount,
    credit_id
  );

  RETURN credit_id;
END;
$$;

REVOKE ALL ON FUNCTION public.claim_daily_deposit_bonus(date) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.claim_daily_deposit_bonus(date) TO authenticated;

NOTIFY pgrst, 'reload schema';

-- Source migration: supabase/migrations/20261204235000_deposit_order_limits_and_usdt_expiry.sql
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

-- Source migration: supabase/migrations/20261215180300_snapshot_usdt_deposit_bonus_rate.sql
ALTER TABLE public.deposits
  ADD COLUMN IF NOT EXISTS bonus_rate_snapshot numeric;

DROP FUNCTION IF EXISTS public.create_usdt_order(numeric, text);

CREATE FUNCTION public.create_usdt_order(_amount numeric, _network text)
RETURNS TABLE (
  order_no text,
  order_amount text,
  inr_value text,
  order_network text,
  order_address text,
  order_created_at timestamptz,
  order_expires_at timestamptz,
  bonus_rate text,
  bonus_inr text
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
  deposit_bonus_rate numeric;
  bonus_amount numeric;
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

  SELECT u.min_usdt_deposit, u.max_usdt_deposit, u.inr_per_usdt, u.bonus_rate
  INTO minimum_amount, maximum_amount, exchange_rate, deposit_bonus_rate
  FROM public.usdt_deposit_settings AS u
  WHERE u.id = true;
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

  order_number := 'U' || to_char(now() AT TIME ZONE 'UTC', 'YYYYMMDDHH24MISS')
    || lpad(floor(random() * 1000000)::text, 6, '0');
  inr_amount := round(_amount * exchange_rate, 2);
  bonus_amount := round(inr_amount * deposit_bonus_rate, 2);
  new_expires_at := now() + interval '15 minutes';

  INSERT INTO public.deposits (
    user_id, amount, bonus_rate_snapshot, status, utr, proof_path,
    payment_method, network, receiver_address, expires_at
  )
  VALUES (
    uid, inr_amount, deposit_bonus_rate, 'pending', order_number, '',
    'usdt', _network, receiving_address, new_expires_at
  );

  RETURN QUERY SELECT
    order_number,
    _amount::text,
    inr_amount::text,
    _network,
    receiving_address,
    now(),
    new_expires_at,
    deposit_bonus_rate::text,
    bonus_amount::text;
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
BEGIN
  IF NOT public.has_role(auth.uid(), 'admin') THEN
    RAISE EXCEPTION 'Forbidden';
  END IF;

  SELECT * INTO d
  FROM public.deposits
  WHERE id = _id AND status = 'pending'
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Request not found or already reviewed.';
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
  ) INTO is_first_approved_deposit;

  SELECT first_deposit_minimum, first_deposit_bonus
  INTO first_minimum, first_bonus
  FROM public.platform_settings
  WHERE id = true;

  UPDATE public.deposits
  SET status = CASE WHEN _approve THEN 'approved' ELSE 'rejected' END,
      reviewed_at = now(),
      extra_bonus = CASE
        WHEN _approve AND is_first_approved_deposit
          AND d.amount >= coalesce(first_minimum, 0)
        THEN coalesce(first_bonus, 0)
        ELSE 0
      END
  WHERE id = _id;

  IF _approve THEN
    UPDATE public.referrals
    SET reward_amount = round(
          coalesce(reward_amount, 0)
          + CASE WHEN is_first_approved_deposit THEN 50 ELSE round(d.amount * 0.01, 2) END,
          2
        ),
        status = 'earned',
        earned_at = coalesce(earned_at, now())
    WHERE referee_id = d.user_id
      AND status = 'pending';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.review_deposit(uuid, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.review_deposit(uuid, boolean) TO authenticated;

NOTIFY pgrst, 'reload schema';

-- Source migration: supabase/migrations/20261215215600_apply_configured_deposit_bonus_rate.sql
DO $$
BEGIN
  IF EXISTS (
    SELECT 1
    FROM pg_attribute
    WHERE attrelid = 'public.deposits'::regclass
      AND attname = 'bonus'
      AND attgenerated <> ''
      AND NOT attisdropped
  ) THEN
    ALTER TABLE public.deposits
      ALTER COLUMN bonus DROP EXPRESSION;
  END IF;
END;
$$;

ALTER TABLE public.deposits
  ADD COLUMN IF NOT EXISTS bonus_rate_snapshot numeric;

CREATE OR REPLACE FUNCTION public.snapshot_deposit_bonus_rate()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  current_bonus_rate numeric;
BEGIN
  IF NEW.payment_method NOT IN ('upi', 'usdt') THEN
    RETURN NEW;
  END IF;

  SELECT u.bonus_rate
  INTO current_bonus_rate
  FROM public.usdt_deposit_settings AS u
  WHERE u.id = true;
  IF NOT FOUND OR current_bonus_rate IS NULL THEN
    RAISE EXCEPTION 'Deposit bonus settings are unavailable.';
  END IF;

  NEW.bonus_rate_snapshot := current_bonus_rate;
  NEW.bonus := round(NEW.amount * current_bonus_rate, 2);
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS deposits_snapshot_bonus_rate ON public.deposits;
CREATE TRIGGER deposits_snapshot_bonus_rate
  BEFORE INSERT ON public.deposits
  FOR EACH ROW
  EXECUTE FUNCTION public.snapshot_deposit_bonus_rate();

DROP FUNCTION IF EXISTS public.create_usdt_order(numeric, text);

CREATE FUNCTION public.create_usdt_order(_amount numeric, _network text)
RETURNS TABLE (
  order_no text,
  order_amount text,
  inr_value text,
  order_network text,
  order_address text,
  order_created_at timestamptz,
  order_expires_at timestamptz,
  bonus_rate text,
  bonus_inr text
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
  deposit_bonus_rate numeric;
  bonus_amount numeric;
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

  SELECT u.min_usdt_deposit, u.max_usdt_deposit, u.inr_per_usdt, u.bonus_rate
  INTO minimum_amount, maximum_amount, exchange_rate, deposit_bonus_rate
  FROM public.usdt_deposit_settings AS u
  WHERE u.id = true;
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
    WHEN 'trc20' THEN s.usdt_trc20_address
    WHEN 'bsc20' THEN s.usdt_bsc20_address
  END
  INTO receiving_address
  FROM public.platform_settings AS s
  WHERE s.id = true;
  IF coalesce(receiving_address, '') = '' THEN
    RAISE EXCEPTION 'The receiving address for this network is not configured.';
  END IF;
  IF _amount <= 0 THEN
    RAISE EXCEPTION 'Enter a positive USDT amount.';
  END IF;

  order_number := 'U' || to_char(now() AT TIME ZONE 'UTC', 'YYYYMMDDHH24MISS')
    || lpad(floor(random() * 1000000)::text, 6, '0');
  inr_amount := round(_amount * exchange_rate, 2);
  bonus_amount := round(inr_amount * deposit_bonus_rate, 2);
  new_expires_at := now() + interval '15 minutes';

  INSERT INTO public.deposits (
    user_id, amount, bonus, bonus_rate_snapshot, status, utr, proof_path,
    payment_method, network, receiver_address, expires_at
  )
  VALUES (
    uid, inr_amount, bonus_amount, deposit_bonus_rate, 'pending', order_number, '',
    'usdt', _network, receiving_address, new_expires_at
  );

  RETURN QUERY SELECT
    order_number,
    _amount::text,
    inr_amount::text,
    _network,
    receiving_address,
    now(),
    new_expires_at,
    deposit_bonus_rate::text,
    bonus_amount::text;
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
  applied_bonus_rate numeric;
BEGIN
  IF NOT public.has_role(auth.uid(), 'admin') THEN
    RAISE EXCEPTION 'Forbidden';
  END IF;

  SELECT *
  INTO d
  FROM public.deposits
  WHERE id = _id AND status = 'pending'
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Request not found or already reviewed.';
  END IF;
  IF coalesce(d.proof_path, '') = '' THEN
    RAISE EXCEPTION 'Payment proof has not been submitted.';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtext(d.user_id::text));
  SELECT NOT EXISTS (
    SELECT 1
    FROM public.deposits AS prior
    WHERE prior.user_id = d.user_id
      AND prior.status = 'approved'
      AND prior.id <> d.id
  )
  INTO is_first_approved_deposit;

  SELECT s.first_deposit_minimum, s.first_deposit_bonus
  INTO first_minimum, first_bonus
  FROM public.platform_settings AS s
  WHERE s.id = true;
  SELECT u.bonus_rate
  INTO deposit_bonus_rate
  FROM public.usdt_deposit_settings AS u
  WHERE u.id = true;
  IF deposit_bonus_rate IS NULL THEN
    RAISE EXCEPTION 'Deposit bonus settings are unavailable.';
  END IF;
  applied_bonus_rate := coalesce(d.bonus_rate_snapshot, deposit_bonus_rate);

  UPDATE public.deposits
  SET status = CASE WHEN _approve THEN 'approved' ELSE 'rejected' END,
      reviewed_at = now(),
      bonus = CASE WHEN _approve THEN round(d.amount * applied_bonus_rate, 2) ELSE 0 END,
      extra_bonus = CASE
        WHEN _approve AND is_first_approved_deposit
          AND d.amount >= first_minimum
        THEN first_bonus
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

-- Source migration: supabase/migrations/20261221223000_local_admin_transaction_access.sql
CREATE TABLE public.local_admins (
  user_id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  granted_by uuid NOT NULL REFERENCES auth.users(id),
  granted_at timestamptz NOT NULL DEFAULT statement_timestamp(),
  revoked_at timestamptz
);

ALTER TABLE public.local_admins ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.local_admins FROM PUBLIC, anon, authenticated;
GRANT ALL ON TABLE public.local_admins TO service_role;

CREATE OR REPLACE FUNCTION public.set_authenticated_transaction_created_at()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = public, pg_temp
AS $$
BEGIN
  IF auth.uid() IS NOT NULL THEN
    NEW.created_at := statement_timestamp();
  END IF;
  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.set_authenticated_transaction_created_at() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER deposits_server_created_at
  BEFORE INSERT ON public.deposits
  FOR EACH ROW EXECUTE FUNCTION public.set_authenticated_transaction_created_at();

CREATE TRIGGER withdrawals_server_created_at
  BEFORE INSERT ON public.withdrawals
  FOR EACH ROW EXECUTE FUNCTION public.set_authenticated_transaction_created_at();

CREATE TRIGGER p2p_transactions_server_created_at
  BEFORE INSERT ON public.p2p_transactions
  FOR EACH ROW EXECUTE FUNCTION public.set_authenticated_transaction_created_at();

CREATE OR REPLACE FUNCTION public.local_admin_has_access()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.local_admins AS la
    WHERE la.user_id = auth.uid()
      AND la.revoked_at IS NULL
  );
$$;

REVOKE ALL ON FUNCTION public.local_admin_has_access() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.local_admin_has_access() TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_list_local_admins()
RETURNS TABLE(user_id uuid, unique_id text, phone text, granted_at timestamptz)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT public.has_role(auth.uid(), 'admin') THEN
    RAISE EXCEPTION 'Admin access required.';
  END IF;

  RETURN QUERY
  SELECT la.user_id, p.unique_id, p.phone, la.granted_at
  FROM public.local_admins AS la
  JOIN public.profiles AS p ON p.id = la.user_id
  WHERE la.revoked_at IS NULL
  ORDER BY la.granted_at DESC;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_list_local_admins() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_local_admins() TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_find_local_admin_candidates(_search text)
RETURNS TABLE(user_id uuid, unique_id text, phone text)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  search_term text := lower(btrim(coalesce(_search, '')));
BEGIN
  IF auth.uid() IS NULL OR NOT public.has_role(auth.uid(), 'admin') THEN
    RAISE EXCEPTION 'Admin access required.';
  END IF;
  IF length(search_term) < 2 OR length(search_term) > 100 THEN
    RAISE EXCEPTION 'Search must be between 2 and 100 characters.';
  END IF;

  RETURN QUERY
  SELECT p.id, p.unique_id, p.phone
  FROM public.profiles AS p
  WHERE (
      strpos(lower(p.unique_id), search_term) > 0
      OR strpos(coalesce(p.phone, ''), search_term) > 0
    )
    AND p.id <> auth.uid()
    AND NOT public.has_role(p.id, 'admin')
    AND NOT EXISTS (
      SELECT 1
      FROM public.local_admins AS la
      WHERE la.user_id = p.id AND la.revoked_at IS NULL
    )
  ORDER BY p.created_at DESC, p.id
  LIMIT 10;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_find_local_admin_candidates(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_find_local_admin_candidates(text) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_add_local_admin(_user_id uuid)
RETURNS timestamptz
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  assignment_time timestamptz := statement_timestamp();
  assigned_user_id uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public.has_role(auth.uid(), 'admin') THEN
    RAISE EXCEPTION 'Admin access required.';
  END IF;
  IF _user_id IS NULL OR _user_id = auth.uid()
    OR NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = _user_id)
    OR public.has_role(_user_id, 'admin') THEN
    RAISE EXCEPTION 'Choose an existing non-admin TataPay account.';
  END IF;

  INSERT INTO public.local_admins (user_id, granted_by, granted_at, revoked_at)
  VALUES (_user_id, auth.uid(), assignment_time, NULL)
  ON CONFLICT (user_id) DO UPDATE
    SET granted_by = EXCLUDED.granted_by,
        granted_at = EXCLUDED.granted_at,
        revoked_at = NULL
    WHERE public.local_admins.revoked_at IS NOT NULL
  RETURNING user_id INTO assigned_user_id;

  IF assigned_user_id IS NULL THEN
    RAISE EXCEPTION 'This account is already a local admin.';
  END IF;

  RETURN assignment_time;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_add_local_admin(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_add_local_admin(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_revoke_local_admin(_user_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT public.has_role(auth.uid(), 'admin') THEN
    RAISE EXCEPTION 'Admin access required.';
  END IF;

  UPDATE public.local_admins
  SET revoked_at = statement_timestamp()
  WHERE user_id = _user_id AND revoked_at IS NULL;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'The local admin is no longer active.';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_revoke_local_admin(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_revoke_local_admin(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.local_admin_list_transactions(_limit integer, _offset integer)
RETURNS TABLE(
  transaction_id uuid,
  transaction_type text,
  customer_id text,
  counterparty_id text,
  amount numeric,
  status text,
  created_at timestamptz
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  cutoff timestamptz;
BEGIN
  SELECT la.granted_at INTO cutoff
  FROM public.local_admins AS la
  WHERE la.user_id = auth.uid() AND la.revoked_at IS NULL;

  IF auth.uid() IS NULL OR cutoff IS NULL THEN
    RAISE EXCEPTION 'Local admin access required.';
  END IF;
  IF _limit IS NULL OR _limit < 1 OR _limit > 101
    OR _offset IS NULL OR _offset < 0 OR _offset > 1000000 THEN
    RAISE EXCEPTION 'Invalid transaction list page.';
  END IF;

  RETURN QUERY
  SELECT tx.transaction_id, tx.transaction_type, tx.customer_id, tx.counterparty_id,
         tx.amount, tx.status, tx.created_at
  FROM (
    SELECT d.id AS transaction_id, 'Deposit'::text AS transaction_type,
           p.unique_id AS customer_id, NULL::text AS counterparty_id,
           d.amount, d.status, d.created_at
    FROM public.deposits AS d
    JOIN public.profiles AS p ON p.id = d.user_id
    WHERE d.created_at > cutoff

    UNION ALL

    SELECT w.id, 'Withdrawal'::text, p.unique_id, NULL::text,
           w.amount, w.status, w.created_at
    FROM public.withdrawals AS w
    JOIN public.profiles AS p ON p.id = w.user_id
    WHERE w.created_at > cutoff

    UNION ALL

    SELECT p2p.id, 'P2P transfer'::text, sender.unique_id, receiver.unique_id,
           p2p.expected_amount, p2p.status, p2p.created_at
    FROM public.p2p_transactions AS p2p
    JOIN public.profiles AS sender ON sender.id = p2p.sender_id
    JOIN public.profiles AS receiver ON receiver.id = p2p.receiver_id
    WHERE p2p.created_at > cutoff
  ) AS tx
  ORDER BY tx.created_at DESC, tx.transaction_id DESC
  LIMIT _limit
  OFFSET _offset;
END;
$$;

REVOKE ALL ON FUNCTION public.local_admin_list_transactions(integer, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.local_admin_list_transactions(integer, integer) TO authenticated;

NOTIFY pgrst, 'reload schema';

-- Source migration: supabase/migrations/20261221225500_local_admin_deposit_reviews.sql
CREATE OR REPLACE FUNCTION public.local_admin_can_read_deposit_proof(_path text)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  cutoff timestamptz;
BEGIN
  SELECT la.granted_at INTO cutoff
  FROM public.local_admins AS la
  WHERE la.user_id = auth.uid() AND la.revoked_at IS NULL;

  IF auth.uid() IS NULL OR cutoff IS NULL THEN
    RETURN false;
  END IF;

  RETURN EXISTS (
    SELECT 1
    FROM public.deposits AS d
    WHERE d.proof_path = _path
      AND d.created_at > cutoff
  );
END;
$$;

REVOKE ALL ON FUNCTION public.local_admin_can_read_deposit_proof(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.local_admin_can_read_deposit_proof(text) TO authenticated;

CREATE POLICY "Local admins read assigned deposit proofs"
  ON storage.objects
  FOR SELECT
  TO authenticated
  USING (
    bucket_id = 'deposit-proofs'
    AND public.local_admin_can_read_deposit_proof(name)
  );

DROP FUNCTION public.local_admin_list_transactions(integer, integer);

CREATE FUNCTION public.local_admin_list_transactions(_limit integer, _offset integer)
RETURNS TABLE(
  transaction_id uuid,
  transaction_type text,
  customer_id text,
  counterparty_id text,
  amount numeric,
  status text,
  created_at timestamptz,
  reference text,
  payment_method text,
  proof_path text
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  cutoff timestamptz;
BEGIN
  SELECT la.granted_at INTO cutoff
  FROM public.local_admins AS la
  WHERE la.user_id = auth.uid() AND la.revoked_at IS NULL;

  IF auth.uid() IS NULL OR cutoff IS NULL THEN
    RAISE EXCEPTION 'Local admin access required.';
  END IF;
  IF _limit IS NULL OR _limit < 1 OR _limit > 101
    OR _offset IS NULL OR _offset < 0 OR _offset > 1000000 THEN
    RAISE EXCEPTION 'Invalid transaction list page.';
  END IF;

  RETURN QUERY
  SELECT tx.transaction_id, tx.transaction_type, tx.customer_id, tx.counterparty_id,
         tx.amount, tx.status, tx.created_at, tx.reference, tx.payment_method, tx.proof_path
  FROM (
    SELECT d.id AS transaction_id, 'Deposit'::text AS transaction_type,
           p.unique_id AS customer_id, NULL::text AS counterparty_id,
           d.amount, d.status, d.created_at, coalesce(d.txid, d.order_no, d.utr) AS reference,
           d.payment_method AS payment_method, d.proof_path AS proof_path
    FROM public.deposits AS d
    JOIN public.profiles AS p ON p.id = d.user_id
    WHERE d.created_at > cutoff

    UNION ALL

    SELECT w.id, 'Withdrawal'::text, p.unique_id, NULL::text,
           w.amount, w.status, w.created_at, NULL::text, w.method, NULL::text
    FROM public.withdrawals AS w
    JOIN public.profiles AS p ON p.id = w.user_id
    WHERE w.created_at > cutoff

    UNION ALL

    SELECT p2p.id, 'P2P transfer'::text, sender.unique_id, receiver.unique_id,
           p2p.expected_amount, p2p.status, p2p.created_at, p2p.extracted_utr,
           'P2P'::text, NULL::text
    FROM public.p2p_transactions AS p2p
    JOIN public.profiles AS sender ON sender.id = p2p.sender_id
    JOIN public.profiles AS receiver ON receiver.id = p2p.receiver_id
    WHERE p2p.created_at > cutoff
  ) AS tx
  ORDER BY tx.created_at DESC, tx.transaction_id DESC
  LIMIT _limit
  OFFSET _offset;
END;
$$;

REVOKE ALL ON FUNCTION public.local_admin_list_transactions(integer, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.local_admin_list_transactions(integer, integer) TO authenticated;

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
    SELECT 1
    FROM public.deposits AS prior
    WHERE prior.user_id = d.user_id
      AND prior.status = 'approved'
      AND prior.id <> d.id
  )
  INTO is_first_approved_deposit;

  SELECT s.first_deposit_minimum, s.first_deposit_bonus
  INTO first_minimum, first_bonus
  FROM public.platform_settings AS s
  WHERE s.id = true;
  SELECT u.bonus_rate
  INTO deposit_bonus_rate
  FROM public.usdt_deposit_settings AS u
  WHERE u.id = true;
  IF deposit_bonus_rate IS NULL THEN
    RAISE EXCEPTION 'Deposit bonus settings are unavailable.';
  END IF;
  applied_bonus_rate := coalesce(d.bonus_rate_snapshot, deposit_bonus_rate);

  UPDATE public.deposits
  SET status = CASE WHEN _approve THEN 'approved' ELSE 'rejected' END,
      reviewed_at = now(),
      bonus = CASE WHEN _approve THEN round(d.amount * applied_bonus_rate, 2) ELSE 0 END,
      extra_bonus = CASE
        WHEN _approve AND is_first_approved_deposit
          AND d.amount >= first_minimum
        THEN first_bonus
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

-- Source migration: supabase/migrations/20261225150000_include_deposit_bonus_tiers_in_public_settings.sql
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
    'first_deposit_bonus_tiers', jsonb_build_array(jsonb_build_object(
      'minimum', s.first_deposit_minimum,
      'bonus', s.first_deposit_bonus
    )),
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

NOTIFY pgrst, 'reload schema';

-- Source migration: supabase/migrations/20261225160000_tatapay_inr_deposit_offers.sql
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

-- Source migration: supabase/migrations/20261225231300_tatapay_ai_announcement_posters.sql
BEGIN;

ALTER TABLE public.platform_settings
  ADD COLUMN IF NOT EXISTS announcement_image_path text;

INSERT INTO storage.buckets (
  id,
  name,
  public,
  file_size_limit,
  allowed_mime_types
)
VALUES (
  'announcement-posters',
  'announcement-posters',
  true,
  5242880,
  ARRAY['image/png', 'image/jpeg', 'image/webp']::text[]
)
ON CONFLICT (id) DO UPDATE
SET public = EXCLUDED.public,
    file_size_limit = EXCLUDED.file_size_limit,
    allowed_mime_types = EXCLUDED.allowed_mime_types;

DROP POLICY IF EXISTS "Anyone can view announcement posters" ON storage.objects;
CREATE POLICY "Anyone can view announcement posters"
  ON storage.objects
  FOR SELECT
  TO anon, authenticated
  USING (bucket_id = 'announcement-posters');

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
    'announcement_image_path', s.announcement_image_path,
    'support_contact', s.support_contact,
    'faqs', s.faqs
  )
  FROM public.platform_settings AS s
  CROSS JOIN public.usdt_deposit_settings AS u
  WHERE s.id = true AND u.id = true
$$;

REVOKE ALL ON FUNCTION public.get_public_app_settings() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_public_app_settings() TO anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.update_admin_announcement_image(_image_path text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT coalesce(public.has_role(auth.uid(), 'admin'), false) THEN
    RAISE EXCEPTION 'Admin access required.';
  END IF;

  IF _image_path IS NOT NULL
     AND _image_path !~ '^announcements/[0-9a-f-]{36}\.(png|jpg|webp)$' THEN
    RAISE EXCEPTION 'Invalid announcement poster path.';
  END IF;

  UPDATE public.platform_settings
  SET announcement_image_path = _image_path,
      updated_at = now(),
      updated_by = auth.uid()
  WHERE id = true;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Platform settings are unavailable.';
  END IF;

  INSERT INTO public.admin_audit_log (actor_id, action, details)
  VALUES (
    auth.uid(),
    'announcement_poster_updated',
    jsonb_build_object('image_path', _image_path)
  );
END;
$$;

REVOKE ALL ON FUNCTION public.update_admin_announcement_image(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.update_admin_announcement_image(text) TO authenticated;

NOTIFY pgrst, 'reload schema';
COMMIT;

-- Source migration: supabase/migrations/20261228210000_support_issue_reports.sql
CREATE TABLE public.support_reports (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL DEFAULT auth.uid() REFERENCES public.profiles(id) ON DELETE CASCADE,
  issue_type text NOT NULL CHECK (issue_type IN ('deposit', 'withdrawal')),
  transaction_reference text,
  description text NOT NULL CHECK (char_length(btrim(description)) BETWEEN 10 AND 1000),
  status text NOT NULL DEFAULT 'submitted'
    CHECK (status IN ('submitted', 'in_review', 'resolved', 'rejected')),
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT support_reports_reference_length CHECK (
    transaction_reference IS NULL
    OR char_length(btrim(transaction_reference)) BETWEEN 1 AND 100
  )
);

CREATE INDEX support_reports_user_created_at_idx
  ON public.support_reports (user_id, created_at DESC);

ALTER TABLE public.support_reports ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.support_reports FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT ON TABLE public.support_reports TO authenticated;

CREATE POLICY "Users and admins can read support reports"
  ON public.support_reports
  FOR SELECT
  TO authenticated
  USING (user_id = auth.uid() OR public.has_role(auth.uid(), 'admin'));

CREATE POLICY "Users can submit their own support reports"
  ON public.support_reports
  FOR INSERT
  TO authenticated
  WITH CHECK (user_id = auth.uid() AND status = 'submitted');

NOTIFY pgrst, 'reload schema';
