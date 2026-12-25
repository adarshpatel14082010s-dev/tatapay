export const MIN_WITHDRAWAL_AMOUNT = 100

export function isValidUpiId(value: string): boolean {
  return value.length <= 100 && /^[A-Za-z0-9._-]{2,100}@[A-Za-z0-9.-]{2,64}$/.test(value)
}

export type BankTransferDetails = {
  accountHolderName: string
  accountNumber: string
  ifsc: string
}

export function isValidBankTransferDetails(details: BankTransferDetails): boolean {
  return details.accountHolderName.trim().length >= 2
    && details.accountHolderName.trim().length <= 100
    && /^\d{6,20}$/.test(details.accountNumber.trim())
    && /^[A-Z]{4}0[A-Z0-9]{6}$/i.test(details.ifsc.trim())
}

export function isValidWithdrawalAmount(amount: number, minimum = MIN_WITHDRAWAL_AMOUNT): boolean {
  return Number.isFinite(amount) && Number.isFinite(minimum) && minimum > 0 && amount >= minimum
}
