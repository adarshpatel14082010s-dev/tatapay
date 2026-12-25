import { createServerFn } from '@tanstack/react-start'
import { getRequest } from '@tanstack/react-start/server'
import { z } from 'zod'

type SupabaseAdminClient = typeof import('@/integrations/supabase/client.server').supabaseAdmin

const consentInput = z.object({
  receiverId: z.string().uuid(),
  aaHandle: z.string().trim().min(2).max(100),
})

const verifyInput = z.object({
  txnId: z.string().uuid(),
  receiverId: z.string().uuid(),
  expectedAmount: z.number().positive(),
})

async function getAuthUserId(request: Request, supabaseAdmin: SupabaseAdminClient) {
  const authHeader = request.headers.get('authorization')
  if (!authHeader || !authHeader.startsWith('Bearer ')) return null
  const token = authHeader.substring(7)
  const { data, error } = await supabaseAdmin.auth.getUser(token)
  if (error || !data?.user) return null
  return data.user.id
}

export const create24HrConsent = createServerFn({ method: 'POST' })
  .inputValidator((d) => consentInput.parse(d))
  .handler(async ({ data }) => {
    const { supabaseAdmin } = await import('@/integrations/supabase/client.server')
    const userId = await getAuthUserId(getRequest(), supabaseAdmin)
    if (!userId) return { ok: false as const, error: 'Authentication required.' }

    const { receiverId, aaHandle } = data
    const useMock = process.env['USE_MOCK_AA'] === 'true'
    const aaBaseUrl = process.env['AA_BASE_URL']
    const aaApiKey = process.env['AA_API_KEY']

    const consentId = `CONSENT_${Date.now()}_${Math.random().toString(36).substring(2, 8).toUpperCase()}`
    const expiresAt = new Date(Date.now() + 24 * 60 * 60 * 1000).toISOString()
    let redirectUrl = `https://aa-gateway.tatapay.app/consent/redirect?consentId=${consentId}`

    if (!useMock && aaBaseUrl && aaApiKey) {
      try {
        const response = await fetch(`${aaBaseUrl.replace(/\/$/, '')}/v1/consent`, {
          method: 'POST',
          headers: { 'Content-Type': 'application/json', 'x-api-key': aaApiKey },
          body: JSON.stringify({ userId, receiverId, aaHandle, consentId, duration: '24h' }),
        })
        if (!response.ok) {
          return { ok: false as const, error: 'Failed to initiate Account Aggregator consent.' }
        }
        const resJson = (await response.json()) as { redirectUrl?: string; url?: string }
        const providerUrl = resJson?.redirectUrl ?? resJson?.url
        if (providerUrl) redirectUrl = providerUrl
      } catch (err) {
        console.error('AA Consent network error:', err)
        return { ok: false as const, error: 'Could not connect to Account Aggregator gateway.' }
      }
    }

    const initialStatus = useMock ? 'ACTIVE' : 'PENDING'
    const { error: insertError } = await supabaseAdmin.from('user_aa_consents').insert({
      user_id: receiverId,
      aa_handle: aaHandle,
      consent_id: consentId,
      status: initialStatus,
      expires_at: expiresAt,
    })

    if (insertError) {
      console.error('Could not save AA consent record:', insertError)
      return { ok: false as const, error: 'Could not save consent record.' }
    }

    return { ok: true as const, consentId, redirectUrl, expiresAt }
  })
export const verifyScreenshotPayment = createServerFn({ method: 'POST' })
  .inputValidator((d) => verifyInput.parse(d))
  .handler(async ({ data }) => {
    const { supabaseAdmin } = await import('@/integrations/supabase/client.server')
    const userId = await getAuthUserId(getRequest(), supabaseAdmin)
    if (!userId) return { ok: false as const, error: 'Authentication required.' }

    const { txnId, receiverId, expectedAmount } = data
    const useMock = process.env['USE_MOCK_AA'] === 'true'
    const aaBaseUrl = process.env['AA_BASE_URL']
    const aaApiKey = process.env['AA_API_KEY']

    const { data: consent, error: consentError } = await supabaseAdmin
      .from('user_aa_consents')
      .select('*')
      .eq('user_id', receiverId)
      .eq('status', 'ACTIVE')
      .gt('expires_at', new Date().toISOString())
      .order('created_at', { ascending: false })
      .limit(1)
      .maybeSingle()

    if (consentError) {
      console.error('Error checking active consent:', consentError)
      return { ok: false as const, error: 'Could not verify Account Aggregator consent.' }
    }

    if (!consent && !useMock) {
      return { ok: false as const, error: 'Receiver has no active 24-hour Account Aggregator consent.' }
    }

    let matchedUtr: string | null = null

    if (useMock) {
      matchedUtr = `UTR${Math.floor(100000 + Math.random() * 900000)}`
    } else if (aaBaseUrl && aaApiKey && consent) {
      try {
        const response = await fetch(`${aaBaseUrl.replace(/\/$/, '')}/v1/statement`, {
          method: 'POST',
          headers: { 'Content-Type': 'application/json', 'x-api-key': aaApiKey },
          body: JSON.stringify({
            consentId: consent.consent_id,
            aaHandle: consent.aa_handle,
            expectedAmount,
          }),
        })
        if (response.ok) {
          const resJson = (await response.json()) as { transaction?: { utr?: string; reference?: string; amount?: number }; utr?: string }
          matchedUtr = resJson?.transaction?.utr || resJson?.transaction?.reference || resJson?.utr || null
        }
      } catch (err) {
        console.error('AA Statement fetch error:', err)
      }
    }

    if (!matchedUtr) {
      await supabaseAdmin
        .from('p2p_transactions')
        .update({ status: 'REJECTED' })
        .eq('id', txnId)
        .eq('sender_id', userId)

      return { ok: false as const, error: 'NOT RECEIVED YET / RETRY' }
    }

    const { data: existingUtr, error: utrCheckError } = await supabaseAdmin
      .from('p2p_transactions')
      .select('id')
      .eq('extracted_utr', matchedUtr)
      .maybeSingle()

    if (utrCheckError) {
      console.error('Error checking UTR uniqueness:', utrCheckError)
      return { ok: false as const, error: 'Verification check failed.' }
    }

    if (existingUtr && existingUtr.id !== txnId) {
      await supabaseAdmin
        .from('p2p_transactions')
        .update({ status: 'REJECTED' })
        .eq('id', txnId)
        .eq('sender_id', userId)

      return { ok: false as const, error: 'NOT RECEIVED YET / RETRY (Duplicate UTR)' }
    }

    const { error: updateError } = await supabaseAdmin
      .from('p2p_transactions')
      .update({
        status: 'VERIFIED',
        extracted_utr: matchedUtr,
        verified_at: new Date().toISOString(),
      })
      .eq('id', txnId)
      .eq('sender_id', userId)

    if (updateError) {
      console.error('Could not update p2p transaction:', updateError)
      return { ok: false as const, error: 'Failed to record verified transaction.' }
    }

    return { ok: true as const, verified: true, utr: matchedUtr }
  })

