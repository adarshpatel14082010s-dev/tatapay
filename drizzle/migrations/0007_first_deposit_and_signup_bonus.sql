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