import { describe, expect, it } from 'vitest'
import { isValidBankTransferDetails, isValidUpiId, isValidWithdrawalAmount, MIN_WITHDRAWAL_AMOUNT } from '@/lib/withdrawal'

describe('withdrawal amount limits', () => {
  it('accepts the minimum withdrawal amount', () => {
    expect(MIN_WITHDRAWAL_AMOUNT).toBe(100)
    expect(isValidWithdrawalAmount(100)).toBe(true)
  })

  describe('UPI payout details', () => {
    it('accepts a UPI ID and rejects account text without a valid handle', () => {
      expect(isValidUpiId('user.name-1@upi')).toBe(true)
      expect(isValidUpiId('bank account 123')).toBe(false)
      expect(isValidUpiId('name@upi@extra')).toBe(false)
      expect(isValidUpiId(`${'a'.repeat(98)}@upi`)).toBe(false)
    })
  })

  describe('bank transfer payout details', () => {
    it('requires an account holder, account number, and valid IFSC', () => {
      expect(isValidBankTransferDetails({
        accountHolderName: 'A User',
        accountNumber: '123456789012',
        ifsc: 'ABCD0123456',
      })).toBe(true)
      expect(isValidBankTransferDetails({
        accountHolderName: 'A User',
        accountNumber: '12345',
        ifsc: 'invalid',
      })).toBe(false)
    })
  })

  it('rejects amounts below the minimum and invalid numbers', () => {
    expect(isValidWithdrawalAmount(99.99)).toBe(false)
    expect(isValidWithdrawalAmount(0)).toBe(false)
    expect(isValidWithdrawalAmount(Number.NaN)).toBe(false)
    expect(isValidWithdrawalAmount(Number.POSITIVE_INFINITY)).toBe(false)
  })
})
