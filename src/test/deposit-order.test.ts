import { describe, expect, it } from 'vitest'
import { formatOrderCountdown, getOrderSecondsRemaining } from '@/lib/deposit-order'

describe('INR deposit order countdown', () => {
  it('counts down to the server-provided expiration time', () => {
    expect(getOrderSecondsRemaining('2026-11-09T10:15:00.000Z', Date.parse('2026-11-09T10:00:00.000Z'))).toBe(900)
    expect(getOrderSecondsRemaining('2026-11-09T10:15:00.000Z', Date.parse('2026-11-09T10:15:00.001Z'))).toBe(0)
  })

  it('formats remaining time as minutes and seconds', () => {
    expect(formatOrderCountdown(897)).toBe('14:57')
    expect(formatOrderCountdown(-1)).toBe('00:00')
  })
})
