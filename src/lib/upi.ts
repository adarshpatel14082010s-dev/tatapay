export function createUpiPaymentUrl({
  payeeAddress,
  amount,
}: {
  payeeAddress: string
  amount: number
}): string {
  const params = new URLSearchParams({
    pa: payeeAddress,
    am: amount.toFixed(2),
    cu: 'INR',
  })
  return `upi://pay?${params.toString()}`
}
