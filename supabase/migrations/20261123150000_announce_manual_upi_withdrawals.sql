UPDATE public.platform_settings
SET announcement_active = true,
    announcement_title = 'Withdrawal update',
    announcement_body = 'Enter your correct UPI ID when requesting a withdrawal. The admin will review your request and send the payout to the UPI ID you provided. Please double-check your UPI ID before submitting.',
    updated_at = now()
WHERE id = true;
