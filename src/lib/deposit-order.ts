export function getOrderSecondsRemaining(expiresAt: string, now = Date.now()): number {
  const expiry = Date.parse(expiresAt)
  if (!Number.isFinite(expiry)) return 0
  return Math.max(0, Math.ceil((expiry - now) / 1000))
}

export function formatOrderCountdown(seconds: number): string {
  const remaining = Math.max(0, Math.floor(seconds))
  const minutes = Math.floor(remaining / 60).toString().padStart(2, '0')
  const secs = (remaining % 60).toString().padStart(2, '0')
  return `${minutes}:${secs}`
}
