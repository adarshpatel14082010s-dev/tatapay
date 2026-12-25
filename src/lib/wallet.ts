type AmountRow = { amount: number; status: string; bonus?: number | null; extra_bonus?: number | null }
type CreditRow = { amount: number }
const cents = (value: number) => Math.round(Number(value) * 100)

export function calculateWallet(deposits: AmountRow[], withdrawals: AmountRow[], signupBonus = 0, referralBonus = 0, credits: CreditRow[] = []) {
  const approved = deposits.filter(row => row.status === 'approved')
  const totalDeposits = approved.reduce((sum, row) => sum + cents(row.amount), 0)
  const reward = approved.reduce((sum, row) => sum + cents(row.bonus ?? 0) + cents(row.extra_bonus ?? 0), 0) + cents(signupBonus) + cents(referralBonus)
  const manualCredits = credits.reduce((sum, row) => sum + cents(row.amount), 0)
  const totalWithdrawals = withdrawals.filter(row => row.status === 'approved').reduce((sum, row) => sum + cents(row.amount), 0)
  const reserved = withdrawals.filter(row => row.status === 'pending').reduce((sum, row) => sum + cents(row.amount), 0)
  const balance = totalDeposits + reward + manualCredits - totalWithdrawals
  return { balance: balance / 100, spendable: (balance - reserved) / 100, reserved: reserved / 100,
    totalDeposits: totalDeposits / 100, totalWithdrawals: totalWithdrawals / 100, reward: reward / 100,
    manualCredits: manualCredits / 100,
    pendingDeposits: deposits.filter(row => row.status === 'pending').reduce((sum, row) => sum + cents(row.amount), 0) / 100 }
}
