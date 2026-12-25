UPDATE public.platform_settings
SET inr_min_deposit = 100,
    updated_at = now()
WHERE id = true
  AND inr_min_deposit = 300;
