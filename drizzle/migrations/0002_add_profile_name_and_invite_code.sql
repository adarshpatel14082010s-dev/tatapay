ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS name TEXT;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS invite_code TEXT;
COMMENT ON COLUMN public.profiles.name IS 'Display name entered by the user at registration.';
COMMENT ON COLUMN public.profiles.invite_code IS 'Invite code entered by the user at registration.';