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
