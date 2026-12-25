import { createOpenAI } from '@ai-sdk/openai'
import { streamText } from 'ai'

const RUN = 'X-Lovable-AIG-Run-ID'

export async function generateAuthHelp(problem: string): Promise<string> {
  const apiKey = process.env['LOVABLE_API_KEY']
  if (!apiKey) throw new Error('AI help is not configured.')
  let runId: string | undefined
  const provider = createOpenAI({
    baseURL: 'https://ai.gateway.lovable.dev/v1',
    apiKey,
    headers: { 'Lovable-API-Key': apiKey, 'X-Lovable-AIG-SDK': 'vercel-ai-sdk' },
    fetch: async (input, init) => {
      const h = new Headers(init?.headers)
      if (runId) h.set(RUN, runId)
      const res = await fetch(input, { ...init, headers: h })
      runId ??= res.headers.get(RUN) ?? undefined
      return res
    },
  })
  const result = streamText({
    model: provider.responses('openai/gpt-6-astra'),
    maxRetries: 0,
    system:
      'You are TataPay support. Users sign up with name, password, Indian 10-digit mobile number (+91, starts 6-9) and optional invite code; they sign in with the same mobile number and password. OTP is currently disabled. Password reset is temporarily unavailable — tell them to contact support for it. Give 3-6 short, numbered, practical troubleshooting steps. Reply in the same language/style the user writes in (Hindi, Hinglish or English). Never ask for their password. No markdown headings.',
    messages: [{ role: 'user', content: problem }],
    providerOptions: {
      openai: { store: false, forceReasoning: true, reasoningEffort: 'low', reasoningSummary: 'auto', include: ['reasoning.encrypted_content'] },
    },
  })
  return (await result.text).trim()
}
