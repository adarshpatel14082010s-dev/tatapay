import { act, renderHook, waitFor } from '@testing-library/react'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { supabase } from '@/integrations/supabase/client'
import {
  applyRateToCents,
  DEFAULT_USDT_RATE,
  formatInrCents,
  formatRateAsPercent,
  isValidUsdtDeposit,
  MAX_USDT_DEPOSIT,
  makeOrderNo,
  MIN_USDT_DEPOSIT,
  usdtToInrCents,
} from '@/lib/usdt'
import { loadUsdtRateWithFallback, parseUsdtSettingsResponse, USDT_RATE_CACHE_KEY } from '@/lib/usdt-rate'
import { useUsdtSettings } from '@/hooks/use-usdt-settings'

vi.mock('@/integrations/supabase/client', () => ({
  supabase: { rpc: vi.fn() },
}))

const settingsRow = {
  min_usdt_deposit: '100',
  max_usdt_deposit: '100000',
  inr_per_usdt: '115',
  bonus_rate: '0.042',
}
const storedValues = new Map<string, string>()
const storage = {
  getItem: (key: string) => storedValues.get(key) ?? null,
  setItem: (key: string, value: string) => { storedValues.set(key, value) },
  clear: () => storedValues.clear(),
}

describe('USDT deposit rules', () => {
  beforeEach(() => {
    storage.clear()
    vi.mocked(supabase.rpc).mockReset()
  })

  it('rejects 99 USDT', () => {
    expect(isValidUsdtDeposit('99')).toBe(false)
  })

  it.each(['100', '1000', '100000'])('accepts %s USDT', amount => {
    expect(isValidUsdtDeposit(amount)).toBe(true)
  })

  it('rejects 100001 USDT', () => {
    expect(isValidUsdtDeposit('100001')).toBe(false)
  })

  it('uses configured USDT deposit limits', () => {
    expect(isValidUsdtDeposit('9', '10', '90')).toBe(false)
    expect(isValidUsdtDeposit('10', '10', '90')).toBe(true)
    expect(isValidUsdtDeposit('90', '10', '90')).toBe(true)
    expect(isValidUsdtDeposit('91', '10', '90')).toBe(false)
  })

  it.each(['', 'abc', 'NaN', '-1', '0', 'Infinity', '1.0000001'])('rejects invalid amount %j', amount => {
    expect(isValidUsdtDeposit(amount)).toBe(false)
  })

  it('uses the shared deposit limit constants without a loaded rate', () => {
    expect(MIN_USDT_DEPOSIT).toBe('100')
    expect(MAX_USDT_DEPOSIT).toBe('100000')
    expect(DEFAULT_USDT_RATE).toEqual({ inrPerUsdt: '115', bonusRate: '0.042' })
    expect(isValidUsdtDeposit('1000')).toBe(true)
  })

  it('calculates INR and bonus with integer minor units', () => {
    const amountCents = usdtToInrCents('100', '115')
    expect(amountCents).toBe(1_150_000n)
    expect(applyRateToCents(amountCents!, '0.042')).toBe(48_300n)
    expect(formatInrCents(amountCents! + applyRateToCents(amountCents!, '0.042')!)).toBe('₹ 11,983.00')
    expect(formatRateAsPercent('0.042')).toBe('4.2%')
  })

  it('loads the configured rate', async () => {
    const result = await loadUsdtRateWithFallback(async () => [settingsRow], storage, { now: () => 1_800_000_000_000 })
    expect(result.source).toBe('rpc')
    expect(result.rate).toEqual({ inrPerUsdt: '115', bonusRate: '0.042', fetchedAt: new Date(1_800_000_000_000).toISOString() })
    expect(storage.getItem(USDT_RATE_CACHE_KEY)).toContain('"inrPerUsdt":"115"')
  })

  it('accepts settings with dynamically configured deposit limits', () => {
    expect(parseUsdtSettingsResponse([{ ...settingsRow, min_usdt_deposit: '10', max_usdt_deposit: '90' }]))
      .toEqual({ inrPerUsdt: '115', bonusRate: '0.042' })
  })

  it('uses the last successful rate after the settings API fails', async () => {
    storage.setItem(USDT_RATE_CACHE_KEY, JSON.stringify({
      inrPerUsdt: '115',
      bonusRate: '0.042',
      fetchedAt: '2026-11-08T10:00:00.000Z',
    }))
    let attempts = 0
    const result = await loadUsdtRateWithFallback(async () => {
      attempts++
      throw new Error('RPC unavailable')
    }, storage, { sleep: async () => {} })
    expect(attempts).toBe(3)
    expect(result.rate?.inrPerUsdt).toBe('115')
    expect(result.rate?.bonusRate).toBe('0.042')
    expect(result.source).toBe('cache')
  })

  it('falls back to default rate and bonus after a settings 404', async () => {
    const result = await loadUsdtRateWithFallback(async () => {
      throw new Error('404 Not Found')
    }, storage, { sleep: async () => {}, now: () => 1_800_000_000_000 })
    expect(result.source).toBe('default')
    expect(result.rate).toEqual({
      ...DEFAULT_USDT_RATE,
      fetchedAt: new Date(1_800_000_000_000).toISOString(),
    })
  })

  it('shows loading while the rate request is still pending', async () => {
    let resolveRequest!: (value: { data: typeof settingsRow[]; error: null }) => void
    const pending = new Promise<{ data: typeof settingsRow[]; error: null }>(resolve => { resolveRequest = resolve })
    vi.mocked(supabase.rpc).mockReturnValue({ abortSignal: () => pending } as never)
    const { result } = renderHook(() => useUsdtSettings())
    expect(result.current.loading).toBe(true)
    expect(result.current.rate.inrPerUsdt).toBe('115')
    expect(result.current.rate.bonusRate).toBe('0.042')
    expect(isValidUsdtDeposit('1000')).toBe(true)
    expect(usdtToInrCents('1000', result.current.rate.inrPerUsdt)).toBe(11_500_000n)
    await act(async () => { resolveRequest({ data: [settingsRow], error: null }); await pending })
    await waitFor(() => expect(result.current.rate?.inrPerUsdt).toBe('115'))
    expect(result.current.loading).toBe(false)
  })

  it('refreshes the rate when the page regains focus', async () => {
    let currentSettings = settingsRow
    vi.mocked(supabase.rpc).mockImplementation(() => ({
      abortSignal: () => Promise.resolve({ data: [currentSettings], error: null }),
    }) as never)
    const { result } = renderHook(() => useUsdtSettings())
    await waitFor(() => expect(result.current.rate.inrPerUsdt).toBe('115'))

    currentSettings = { ...settingsRow, inr_per_usdt: '120' }
    act(() => { window.dispatchEvent(new Event('focus')) })

    await waitFor(() => expect(result.current.rate.inrPerUsdt).toBe('120'))
  })

  it('rejects missing, non-numeric, zero, and non-finite rates', () => {
    for (const rate of [null, '', 'NaN', '0', '-1', 'Infinity']) {
      expect(() => parseUsdtSettingsResponse([{ ...settingsRow, inr_per_usdt: rate }])).toThrow('invalid rate value')
    }
  })

  it('builds an order number starting with U', () => {
    expect(makeOrderNo(new Date('2026-11-04T17:11:44Z'))).toMatch(/^U\d{20}$/)
  })
})
