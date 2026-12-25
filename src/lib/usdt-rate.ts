import { DEFAULT_USDT_RATE, isValidUsdtRate, parseDecimalUnits, type UsdtRate } from '@/lib/usdt'

export const USDT_RATE_CACHE_KEY = 'tatapay.usdt-rate.v1'

export type CachedUsdtRate = UsdtRate & { fetchedAt: string }
export type UsdtRateSource = 'rpc' | 'cache' | 'default'

export function createDefaultUsdtRate(now = Date.now()): CachedUsdtRate {
  return { ...DEFAULT_USDT_RATE, fetchedAt: new Date(now).toISOString() }
}

export type UsdtSettingsRow = {
  min_usdt_deposit: string
  max_usdt_deposit: string
  inr_per_usdt: string
  bonus_rate: string
}

export function parseUsdtSettingsResponse(value: unknown): UsdtRate {
  const rows = Array.isArray(value) ? value : [value]
  const row = rows[0]
  if (!row || typeof row !== 'object') throw new Error('The settings API returned no settings row.')

  const settings = row as Partial<UsdtSettingsRow>
  const minimum = typeof settings.min_usdt_deposit === 'string' ? parseDecimalUnits(settings.min_usdt_deposit) : null
  const maximum = typeof settings.max_usdt_deposit === 'string' ? parseDecimalUnits(settings.max_usdt_deposit) : null
  if (minimum === null || maximum === null || minimum <= 0n || maximum < minimum) {
    throw new Error('The settings API returned invalid USDT deposit limits.')
  }
  if (typeof settings.inr_per_usdt !== 'string' || typeof settings.bonus_rate !== 'string') {
    throw new Error('The settings API returned an invalid rate value.')
  }

  const rate = { inrPerUsdt: settings.inr_per_usdt, bonusRate: settings.bonus_rate }
  if (!isValidUsdtRate(rate)) throw new Error('The settings API returned an invalid rate value.')
  return rate
}

export function readUsdtRateCache(storage: Pick<Storage, 'getItem'> | null, now = Date.now()): CachedUsdtRate | null {
  if (!storage) return null
  try {
    const raw = storage.getItem(USDT_RATE_CACHE_KEY)
    if (!raw) return null
    const value: unknown = JSON.parse(raw)
    if (!value || typeof value !== 'object') return null
    const entry = value as Partial<CachedUsdtRate>
    const fetchedAt = typeof entry.fetchedAt === 'string' ? Date.parse(entry.fetchedAt) : Number.NaN
    if (!Number.isFinite(fetchedAt) || fetchedAt > now || typeof entry.inrPerUsdt !== 'string' || typeof entry.bonusRate !== 'string') return null
    const rate = { inrPerUsdt: entry.inrPerUsdt, bonusRate: entry.bonusRate }
    return isValidUsdtRate(rate) ? { ...rate, fetchedAt: new Date(fetchedAt).toISOString() } : null
  } catch {
    return null
  }
}

export function writeUsdtRateCache(storage: Pick<Storage, 'setItem'> | null, value: CachedUsdtRate): void {
  if (!storage || !isValidUsdtRate(value)) return
  try {
    storage.setItem(USDT_RATE_CACHE_KEY, JSON.stringify(value))
  } catch {
    // The live rate remains usable when browser storage is unavailable.
  }
}

type LoadRateOptions = {
  timeoutMs?: number
  retries?: number
  retryDelayMs?: number
  sleep?: (ms: number) => Promise<void>
  now?: () => number
}

export async function loadUsdtRate(
  fetchSettings: (signal: AbortSignal) => Promise<unknown>,
  options: LoadRateOptions = {},
): Promise<CachedUsdtRate> {
  const timeoutMs = options.timeoutMs ?? 8000
  const retries = options.retries ?? 2
  const retryDelayMs = options.retryDelayMs ?? 300
  const sleep = options.sleep ?? (ms => new Promise(resolve => setTimeout(resolve, ms)))
  const now = options.now ?? Date.now
  let lastError: Error = new Error('The settings request failed.')

  for (let attempt = 0; attempt <= retries; attempt++) {
    const controller = new AbortController()
    let timeout: ReturnType<typeof setTimeout> | undefined
    try {
      const response = await Promise.race([
        fetchSettings(controller.signal),
        new Promise<never>((_, reject) => {
          timeout = setTimeout(() => {
            controller.abort()
            reject(new Error('The settings request timed out.'))
          }, timeoutMs)
        }),
      ])
      return { ...parseUsdtSettingsResponse(response), fetchedAt: new Date(now()).toISOString() }
    } catch (cause) {
      lastError = cause instanceof Error ? cause : new Error('The settings request failed.')
      if (attempt < retries) await sleep(retryDelayMs * (attempt + 1))
    } finally {
      if (timeout !== undefined) clearTimeout(timeout)
    }
  }

  throw lastError
}

export async function loadUsdtRateWithFallback(
  fetchSettings: (signal: AbortSignal) => Promise<unknown>,
  storage: Pick<Storage, 'getItem' | 'setItem'> | null,
  options: LoadRateOptions = {},
): Promise<{ rate: CachedUsdtRate; source: UsdtRateSource }> {
  const cached = readUsdtRateCache(storage, options.now?.())
  try {
    const rate = await loadUsdtRate(fetchSettings, options)
    writeUsdtRateCache(storage, rate)
    return { rate, source: 'rpc' }
  } catch {
    if (cached) return { rate: cached, source: 'cache' }
    return { rate: createDefaultUsdtRate(options.now?.()), source: 'default' }
  }
}
