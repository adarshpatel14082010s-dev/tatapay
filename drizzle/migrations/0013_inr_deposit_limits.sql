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
