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
