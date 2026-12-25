const DECIMAL_SCALE = 1_000_000n

export const MIN_USDT_DEPOSIT = '100'
export const MAX_USDT_DEPOSIT = '100000'

export type UsdtRate = {
  inrPerUsdt: string
  bonusRate: string
}

export const DEFAULT_USDT_RATE: UsdtRate = {
  inrPerUsdt: '115',
  bonusRate: '0.042',
}

export function parseDecimalUnits(value: string): bigint | null {
  const input = value.trim()
  if (input.length > 32) return null
  const match = /^(\d+)(?:\.(\d{0,6}))?$/.exec(input)
  if (!match) return null
  const whole = match[1]
  if (whole === undefined) return null
  const fraction = (match[2] ?? '').padEnd(6, '0')
  return BigInt(whole) * DECIMAL_SCALE + BigInt(fraction || '0')
}

export function isValidUsdtRate(value: UsdtRate): boolean {
  const rate = parseDecimalUnits(value.inrPerUsdt)
  const bonusRate = parseDecimalUnits(value.bonusRate)
  return rate !== null && bonusRate !== null && rate > 0n
    && bonusRate >= 0n && bonusRate < DECIMAL_SCALE
}

export function isValidUsdtDeposit(
  amount: string,
  minimumAmount = MIN_USDT_DEPOSIT,
  maximumAmount = MAX_USDT_DEPOSIT,
): boolean {
  const value = parseDecimalUnits(amount)
  const minimum = parseDecimalUnits(minimumAmount)
  const maximum = parseDecimalUnits(maximumAmount)
  return value !== null && minimum !== null && maximum !== null
    && minimum > 0n && maximum >= minimum && value >= minimum && value <= maximum
}

function roundDivide(numerator: bigint, denominator: bigint): bigint {
  return (numerator + denominator / 2n) / denominator
}

export function usdtToInrCents(amount: string, rate: string): bigint | null {
  const amountUnits = parseDecimalUnits(amount)
  const rateUnits = parseDecimalUnits(rate)
  if (amountUnits === null || rateUnits === null) return null
  return roundDivide(amountUnits * rateUnits, DECIMAL_SCALE * 10_000n)
}

export function applyRateToCents(cents: bigint, rate: string): bigint | null {
  const rateUnits = parseDecimalUnits(rate)
  if (rateUnits === null) return null
  return roundDivide(cents * rateUnits, DECIMAL_SCALE)
}

export function parseInrCents(amount: string): bigint | null {
  const input = amount.trim()
  if (input.length > 32) return null
  const match = /^(\d+)(?:\.(\d{0,2}))?$/.exec(input)
  if (!match || match[1] === undefined) return null
  const fraction = (match[2] ?? '').padEnd(2, '0')
  return BigInt(match[1]) * 100n + BigInt(fraction || '0')
}

export function formatInrCents(cents: bigint): string {
  const whole = cents / 100n
  const fraction = (cents % 100n).toString().padStart(2, '0')
  return `₹ ${new Intl.NumberFormat('en-IN').format(whole)}.${fraction}`
}

export function formatUsdtAmount(value: string): string {
  const units = parseDecimalUnits(value)
  if (units === null) return value
  const whole = units / DECIMAL_SCALE
  const fractional = (units % DECIMAL_SCALE).toString().padStart(6, '0').replace(/0+$/, '')
  return `${new Intl.NumberFormat('en-IN').format(whole)}${fractional ? `.${fractional}` : ''}`
}

export function formatRateAsPercent(rate: string): string {
  const units = parseDecimalUnits(rate)
  if (units === null) return ''
  const percentUnits = units * 100n
  const whole = percentUnits / DECIMAL_SCALE
  const fractional = (percentUnits % DECIMAL_SCALE).toString().padStart(6, '0').replace(/0+$/, '')
  return `${whole}${fractional ? `.${fractional}` : ''}%`
}

export function inrToUsdtDisplay(amount: string, rate: string): string {
  const cents = parseInrCents(amount)
  const rateUnits = parseDecimalUnits(rate)
  if (cents === null || rateUnits === null || rateUnits === 0n) return '—'
  const usdtCents = roundDivide(cents * DECIMAL_SCALE, rateUnits)
  const whole = usdtCents / 100n
  const fractional = (usdtCents % 100n).toString().padStart(2, '0')
  return `${new Intl.NumberFormat('en-IN').format(whole)}.${fractional}`
}

export function makeOrderNo(date = new Date()) {
  const p = (n: number, len: number) => String(n).padStart(len, '0')
  return 'U' + p(date.getUTCFullYear(), 4) + p(date.getUTCMonth() + 1, 2) + p(date.getUTCDate(), 2)
    + p(date.getUTCHours(), 2) + p(date.getUTCMinutes(), 2) + p(date.getUTCSeconds(), 2)
    + p(Math.floor(Math.random() * 1000000), 6)
}
