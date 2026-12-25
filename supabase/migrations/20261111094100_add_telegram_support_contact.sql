UPDATE public.platform_settings
SET support_contact = 'https://t.me/MintPaysupport'
WHERE id = true AND btrim(support_contact) = '';
