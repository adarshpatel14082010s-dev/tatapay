import { createServerFn } from '@tanstack/react-start'
import { z } from 'zod'

export const getAuthHelp = createServerFn({ method: 'POST' })
  .inputValidator((d) => z.object({ problem: z.string().trim().min(5).max(500) }).parse(d))
  .handler(async ({ data }) => {
    const { generateAuthHelp } = await import('./auth-help.server')
    try {
      const steps = await generateAuthHelp(data.problem)
      if (!steps) return { ok: false as const, error: 'Could not prepare help right now. Please try again later.' }
      return { ok: true as const, steps }
    } catch (err) {
      console.error(err)
      const status = (err as { statusCode?: number }).statusCode
      const msg = status === 429 ? 'Too many requests. Please wait a minute and try again.'
        : status === 402 ? 'AI help is temporarily unavailable.'
        : 'Could not prepare help right now. Please try again later.'
      return { ok: false as const, error: msg }
    }
  })
