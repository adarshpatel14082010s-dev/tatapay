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
