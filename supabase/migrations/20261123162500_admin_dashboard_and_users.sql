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
