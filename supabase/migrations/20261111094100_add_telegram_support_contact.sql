UPDATE public.platform_settings
SET support_contact = 'https://t.me/TataPaysupport'
WHERE id = true AND btrim(support_contact) = '';
