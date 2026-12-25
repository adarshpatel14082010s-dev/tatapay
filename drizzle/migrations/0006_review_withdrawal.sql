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