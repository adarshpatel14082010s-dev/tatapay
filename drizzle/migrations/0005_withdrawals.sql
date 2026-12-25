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