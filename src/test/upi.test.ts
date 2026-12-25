import { describe, expect, it } from 'vitest'
import { createUpiPaymentUrl } from '@/lib/upi'

describe('UPI payment links', () => {
  it('creates a payment-app link with the receiver and exact INR amount', () => {
    const url = new URL(createUpiPaymentUrl({
      payeeAddress: 'merchant@upi',
      amount: 300,
    }))

    expect(url.protocol).toBe('upi:')
    expect(url.hostname).toBe('pay')
    expect(url.searchParams.get('pa')).toBe('merchant@upi')
    expect(url.searchParams.has('pn')).toBe(false)
    expect(url.searchParams.get('am')).toBe('300.00')
    expect(url.searchParams.get('cu')).toBe('INR')
    expect(url.searchParams.has('tn')).toBe(false)
  })
})
