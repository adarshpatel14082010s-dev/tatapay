import { describe, expect, it } from 'vitest'
import { calculateWallet } from '@/lib/wallet'

const deposits = [{ amount: 6996, bonus: 293.83, status: 'approved' }, { amount: 1000, bonus: 42, status: 'pending' }]
describe('wallet rules', () => {
  it('credits only approved deposits including the 4.2% reward', () => {
    expect(calculateWallet(deposits, []).balance).toBe(7289.83)
  })
  it('deducts approved withdrawals and updates total withdrawals', () => {
    const wallet = calculateWallet(deposits, [{ amount: 1000, status: 'approved' }])
    expect(wallet.balance).toBe(6289.83)
    expect(wallet.totalWithdrawals).toBe(1000)
  })
  it('reserves pending funds without counting them as completed withdrawals', () => {
    const wallet = calculateWallet(deposits, [{ amount: 1000, status: 'pending' }])
    expect(wallet.balance).toBe(7289.83)
    expect(wallet.spendable).toBe(6289.83)
    expect(wallet.totalWithdrawals).toBe(0)
  })
  it('approval does not deduct reserved funds twice', () => {
    expect(calculateWallet(deposits, [{ amount: 1000, status: 'approved' }]).spendable).toBe(6289.83)
  })
  it('rejected withdrawals do not debit or reserve money', () => {
    expect(calculateWallet(deposits, [{ amount: 1000, status: 'rejected' }]).spendable).toBe(7289.83)
  })
  it('adds ₹200 first-deposit bonus and ₹70 signup bonus', () => {
    expect(calculateWallet([{ amount: 500, bonus: 21, extra_bonus: 200, status: 'approved' }], [], 70).balance).toBe(791)
  })
  it('includes earned referral rewards in balance and spendable funds', () => {
    const wallet = calculateWallet(deposits, [{ amount: 1000, status: 'pending' }], 0, 50)
    expect(wallet.balance).toBe(7339.83)
    expect(wallet.spendable).toBe(6339.83)
  })
  it('adds manual wallet credits to withdrawable balance without counting them as deposits', () => {
    const wallet = calculateWallet(deposits, [{ amount: 1000, status: 'pending' }], 0, 0, [{ amount: 250 }])
    expect(wallet.balance).toBe(7539.83)
    expect(wallet.spendable).toBe(6539.83)
    expect(wallet.totalDeposits).toBe(6996)
    expect(wallet.manualCredits).toBe(250)
  })
})