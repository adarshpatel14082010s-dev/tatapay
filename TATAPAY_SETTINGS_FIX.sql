BEGIN;

CREATE OR REPLACE FUNCTION public.get_public_app_settings()
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT jsonb_build_object(
    'inr_min_deposit', s.inr_min_deposit,
    'inr_max_deposit', s.inr_max_deposit,
    'inr_deposits_enabled', s.inr_deposits_enabled,
    'usdt_min_deposit', u.min_usdt_deposit,
    'usdt_max_deposit', u.max_usdt_deposit,
    'inr_per_usdt', u.inr_per_usdt,
    'bonus_rate', u.bonus_rate,
    'usdt_deposits_enabled', s.usdt_deposits_enabled,
    'usdt_trc20_address', s.usdt_trc20_address,
    'usdt_bsc20_address', s.usdt_bsc20_address,
    'min_withdrawal', s.min_withdrawal,
    'withdrawals_enabled', s.withdrawals_enabled,
    'withdrawal_methods', to_jsonb(s.withdrawal_methods),
    'first_deposit_minimum', s.first_deposit_minimum,
    'first_deposit_bonus', s.first_deposit_bonus,
    'first_deposit_bonus_tiers', jsonb_build_array(jsonb_build_object(
      'minimum', s.first_deposit_minimum,
      'bonus', s.first_deposit_bonus
    )),
    'referral_reward', s.referral_reward,
    'referral_enabled', s.referral_enabled,
    'referral_active', s.referral_enabled
      AND (s.referral_starts_at IS NULL OR s.referral_starts_at <= now())
      AND (s.referral_ends_at IS NULL OR s.referral_ends_at >= now()),
    'announcement_active', s.announcement_active,
    'announcement_title', s.announcement_title,
    'announcement_body', s.announcement_body,
    'support_contact', s.support_contact,
    'faqs', s.faqs
  )
  FROM public.platform_settings AS s
  CROSS JOIN public.usdt_deposit_settings AS u
  WHERE s.id = true AND u.id = true
$$;

REVOKE ALL ON FUNCTION public.get_public_app_settings() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_public_app_settings() TO anon, authenticated, service_role;

NOTIFY pgrst, 'reload schema';

COMMIT;
