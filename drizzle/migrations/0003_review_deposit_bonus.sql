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