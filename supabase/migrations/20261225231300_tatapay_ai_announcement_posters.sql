BEGIN;

ALTER TABLE public.platform_settings
  ADD COLUMN IF NOT EXISTS announcement_image_path text;

INSERT INTO storage.buckets (
  id,
  name,
  public,
  file_size_limit,
  allowed_mime_types
)
VALUES (
  'announcement-posters',
  'announcement-posters',
  true,
  5242880,
  ARRAY['image/png', 'image/jpeg', 'image/webp']::text[]
)
ON CONFLICT (id) DO UPDATE
SET public = EXCLUDED.public,
    file_size_limit = EXCLUDED.file_size_limit,
    allowed_mime_types = EXCLUDED.allowed_mime_types;

DROP POLICY IF EXISTS "Anyone can view announcement posters" ON storage.objects;
CREATE POLICY "Anyone can view announcement posters"
  ON storage.objects
  FOR SELECT
  TO anon, authenticated
  USING (bucket_id = 'announcement-posters');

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
    'inr_bonus_rate', s.inr_bonus_rate,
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
    'first_deposit_bonus_tiers', s.first_deposit_bonus_tiers,
    'second_deposit_bonus_tiers', s.second_deposit_bonus_tiers,
    'referral_reward', s.referral_reward,
    'referral_enabled', s.referral_enabled,
    'referral_active', s.referral_enabled
      AND (s.referral_starts_at IS NULL OR s.referral_starts_at <= now())
      AND (s.referral_ends_at IS NULL OR s.referral_ends_at >= now()),
    'announcement_active', s.announcement_active,
    'announcement_title', s.announcement_title,
    'announcement_body', s.announcement_body,
    'announcement_image_path', s.announcement_image_path,
    'support_contact', s.support_contact,
    'faqs', s.faqs
  )
  FROM public.platform_settings AS s
  CROSS JOIN public.usdt_deposit_settings AS u
  WHERE s.id = true AND u.id = true
$$;

REVOKE ALL ON FUNCTION public.get_public_app_settings() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_public_app_settings() TO anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.update_admin_announcement_image(_image_path text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT coalesce(public.has_role(auth.uid(), 'admin'), false) THEN
    RAISE EXCEPTION 'Admin access required.';
  END IF;

  IF _image_path IS NOT NULL
     AND _image_path !~ '^announcements/[0-9a-f-]{36}\.(png|jpg|webp)$' THEN
    RAISE EXCEPTION 'Invalid announcement poster path.';
  END IF;

  UPDATE public.platform_settings
  SET announcement_image_path = _image_path,
      updated_at = now(),
      updated_by = auth.uid()
  WHERE id = true;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Platform settings are unavailable.';
  END IF;

  INSERT INTO public.admin_audit_log (actor_id, action, details)
  VALUES (
    auth.uid(),
    'announcement_poster_updated',
    jsonb_build_object('image_path', _image_path)
  );
END;
$$;

REVOKE ALL ON FUNCTION public.update_admin_announcement_image(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.update_admin_announcement_image(text) TO authenticated;

NOTIFY pgrst, 'reload schema';
COMMIT;
