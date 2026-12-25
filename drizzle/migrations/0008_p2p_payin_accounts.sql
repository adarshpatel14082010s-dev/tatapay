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