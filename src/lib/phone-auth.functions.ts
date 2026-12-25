import { createServerFn } from '@tanstack/react-start'
import { z } from 'zod'

type SupabaseAdminClient = typeof import('@/integrations/supabase/client.server').supabaseAdmin

export const phoneEmail = (digits: string) => `${digits}@phone.tatapay.app`

async function findReferrerId(admin: SupabaseAdminClient, inviteCode?: string) {
  const code = inviteCode?.trim().toUpperCase()
  if (!code) return { referrerId: null, error: null }
  const { data: settingsData, error: settingsError } = await admin.rpc('get_public_app_settings')
  if (settingsError) {
    console.error('Could not load referral campaign settings.', settingsError)
    return { referrerId: null, error: 'Could not validate the invite code. Please try again.' }
  }
  const settings = settingsData as { referral_active?: unknown } | null
  if (!settings?.referral_active) {
    return { referrerId: null, error: 'The referral campaign is not currently active.' }
  }
  const { data, error } = await admin.from('profiles').select('id').eq('unique_id', code).maybeSingle()
  if (error) {
    console.error('Could not validate referral code.', error)
    return { referrerId: null, error: 'Could not validate the invite code. Please try again.' }
  }
  if (!data) return { referrerId: null, error: 'That invite code was not found. Check it and try again.' }
  return { referrerId: data.id, error: null }
}

async function saveNewProfile(
  admin: SupabaseAdminClient,
  userId: string,
  name: string | null,
  inviteCode: string | undefined,
  referrerId: string | null,
) {
  const normalizedCode = inviteCode?.trim().toUpperCase() || null
  const { error: profileError } = await admin
    .from('profiles')
    .update({ name, invite_code: normalizedCode })
    .eq('id', userId)
  if (profileError) throw profileError

  if (referrerId) {
    const { error: referralError } = await admin.from('referrals').insert({
      referee_id: userId,
      referrer_id: referrerId,
      reward_amount: 0,
    })
    if (referralError) throw referralError
  }
}

const regInput = z.object({
  phone: z.string().regex(/^[6-9]\d{9}$/),
  password: z.string().min(6).max(72),
  name: z.string().trim().min(2).max(60),
  inviteCode: z.string().trim().max(40).optional(),
})

// Accounts are created with phone and password; no OTP gateway is configured.
export const registerWithPassword = createServerFn({ method: 'POST' })
  .inputValidator((d) => regInput.parse(d))
  .handler(async ({ data }) => {
    const digits = `91${data.phone}`
    const { supabaseAdmin } = await import('@/integrations/supabase/client.server')
    const { data: existing, error: profileLookupError } = await supabaseAdmin.from('profiles').select('id').eq('phone', digits).maybeSingle()
    if (profileLookupError) {
      console.error('Could not check for an existing profile.', profileLookupError)
      return { ok: false as const, error: 'Could not verify this number. Please try again.' }
    }
    if (existing) return { ok: false as const, error: 'This number is already registered. Please sign in.' }
    const referral = await findReferrerId(supabaseAdmin, data.inviteCode)
    if (referral.error) return { ok: false as const, error: referral.error }
    const email = phoneEmail(digits)
    const { data: created, error } = await supabaseAdmin.auth.admin.createUser({ email, password: data.password, email_confirm: true, phone: digits, phone_confirm: true })
    if (error || !created?.user) {
      console.error(error)
      const m = error?.message ?? ''
      const msg = /already/i.test(m) ? 'This number is already registered. Please sign in.' : /weak|easy to guess|pwned/i.test(m) ? 'This password is too common and easy to guess. Please choose a stronger password (mix letters, numbers and symbols).' : 'Could not create account. Please try again.'
      return { ok: false as const, error: msg }
    }
    try {
      await saveNewProfile(supabaseAdmin, created.user.id, data.name, data.inviteCode, referral.referrerId)
    } catch (saveError) {
      console.error('Could not save the new profile and referral.', saveError)
      const { error: rollbackError } = await supabaseAdmin.auth.admin.deleteUser(created.user.id)
      if (rollbackError) console.error('Could not roll back the new auth user.', rollbackError)
      return { ok: false as const, error: 'Could not save your account. Please try again.' }
    }
    return { ok: true as const, email }
  })
