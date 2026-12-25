import { useState } from 'react'
import { Link } from '@tanstack/react-router'
import { ArrowDownLeft, CircleAlert, Clock3, Landmark, Smartphone } from 'lucide-react'
import { Button } from '@/components/ui/button'
import { Skeleton } from '@/components/ui/skeleton'
import { supabase } from '@/lib/db'
import { usePlatformSettings } from '@/hooks/use-platform-settings'
import { useWallet } from '@/hooks/use-wallet'
import {
  isValidBankTransferDetails,
  isValidUpiId,
  MIN_WITHDRAWAL_AMOUNT,
} from '@/lib/withdrawal'
import { PageHeading } from './shell'
import { TransactionListSkeleton } from './data-skeletons'

type Method = 'UPI' | 'Bank transfer'

const inr = (amount: number) => `₹${amount.toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}`

export function WithdrawPage() {
  const wallet = useWallet()
  const { settings, loading: settingsLoading, error: settingsError } = usePlatformSettings()
  const [method, setMethod] = useState<Method>('UPI')
  const [upiId, setUpiId] = useState('')
  const [accountHolderName, setAccountHolderName] = useState('')
  const [accountNumber, setAccountNumber] = useState('')
  const [ifsc, setIfsc] = useState('')
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState('')
  const [success, setSuccess] = useState('')

  const minimum = settings?.min_withdrawal ?? MIN_WITHDRAWAL_AMOUNT
  const withdrawalsEnabled = settings?.withdrawals_enabled === true
  const available = Math.max(0, wallet.spendable)
  const pendingRequests = [...wallet.withdrawals]
    .filter((withdrawal) => withdrawal.status === 'pending')
    .sort((left, right) => Date.parse(right.created_at) - Date.parse(left.created_at))

  async function submitRequest(event: React.FormEvent<HTMLFormElement>) {
    event.preventDefault()
    setError('')
    setSuccess('')

    if (!wallet.userId) {
      setError('Sign in before requesting a withdrawal.')
      return
    }
    if (wallet.loading || settingsLoading || settingsError) {
      setError('Please wait for your balance and withdrawal settings to load.')
      return
    }
    if (!withdrawalsEnabled) {
      setError('Withdrawals are temporarily unavailable.')
      return
    }
    if (available < minimum) {
      setError(`Your available balance must be at least ${inr(minimum)}.`)
      return
    }

    let account: string
    if (method === 'UPI') {
      if (!isValidUpiId(upiId.trim())) {
        setError('Enter a valid UPI ID.')
        return
      }
      account = upiId.trim()
    } else {
      const details = {
        accountHolderName,
        accountNumber,
        ifsc,
      }
      if (!isValidBankTransferDetails(details)) {
        setError('Enter a valid account holder name, account number and IFSC.')
        return
      }
      account = JSON.stringify({
        account_holder_name: accountHolderName.trim(),
        account_number: accountNumber.trim(),
        ifsc: ifsc.trim().toUpperCase(),
      })
    }

    setBusy(true)
    const { error: requestError } = await supabase.rpc('request_withdrawal', {
      _method: method,
      _account: account,
    })
    setBusy(false)

    if (requestError) {
      setError(requestError.message)
      return
    }

    setSuccess('Withdrawal request sent. Your available balance is reserved while it is reviewed.')
    wallet.refresh()
  }

  return (
    <>
      <PageHeading title="Withdraw" subtitle="Choose where your payout should be sent." />

      {wallet.error && <p className="error-text" role="alert">{wallet.error}</p>}
      {settingsError && <p className="error-text" role="alert">{settingsError}</p>}

      <section className="balance-card">
        <div className="balance-label"><ArrowDownLeft size={17} /> Available to withdraw</div>
        <div className="balance-number"><span>₹</span>{wallet.loading ? <Skeleton className="inline-block h-9 w-36 align-middle bg-white/20" aria-label="Loading available balance" /> : available.toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}</div>
        <div className="balance-bottom">
          <span>Minimum {inr(minimum)}</span>
          <span>Reserved {wallet.loading ? <Skeleton className="inline-block h-4 w-16 align-middle bg-white/20" aria-label="Loading reserved balance" /> : inr(wallet.reserved)}</span>
        </div>
      </section>

      {wallet.userId === null && !wallet.loading ? (
        <section className="form-panel mt-4 text-center">
          <p className="mb-4 text-sm text-muted-foreground">Sign in to review your balance and request a payout.</p>
          <Button asChild className="form-submit"><Link to="/auth">Sign in</Link></Button>
        </section>
      ) : (
        <section className="form-panel mt-4">
          <h2 className="mb-3 font-semibold">Payout details</h2>
          {!withdrawalsEnabled && !settingsLoading && !settingsError && (
            <p className="mb-3 rounded-lg border border-border bg-muted p-3 text-sm text-muted-foreground" role="status">
              Withdrawals are temporarily unavailable.
            </p>
          )}

          <div className="method-tabs mb-4" role="group" aria-label="Payout method">
            <Button type="button" variant={method === 'UPI' ? 'default' : 'secondary'} className="method-tab" onClick={() => setMethod('UPI')}>
              <Smartphone size={17} /> UPI
            </Button>
            <Button type="button" variant={method === 'Bank transfer' ? 'default' : 'secondary'} className="method-tab" onClick={() => setMethod('Bank transfer')}>
              <Landmark size={17} /> Bank transfer
            </Button>
          </div>

          <form onSubmit={submitRequest} className="space-y-3">
            {method === 'UPI' ? (
              <>
                <label className="field-label" htmlFor="withdraw-upi">UPI ID</label>
                <input id="withdraw-upi" className="form-input" value={upiId} onChange={(event) => setUpiId(event.target.value)} maxLength={100} autoComplete="off" placeholder="name@upi" />
              </>
            ) : (
              <>
                <label className="field-label" htmlFor="withdraw-holder">Account holder name</label>
                <input id="withdraw-holder" className="form-input" value={accountHolderName} onChange={(event) => setAccountHolderName(event.target.value)} maxLength={100} autoComplete="name" />
                <label className="field-label" htmlFor="withdraw-account">Account number</label>
                <input id="withdraw-account" className="form-input" inputMode="numeric" value={accountNumber} onChange={(event) => setAccountNumber(event.target.value.replace(/\D/g, ''))} maxLength={20} autoComplete="off" />
                <label className="field-label" htmlFor="withdraw-ifsc">IFSC</label>
                <input id="withdraw-ifsc" className="form-input uppercase" value={ifsc} onChange={(event) => setIfsc(event.target.value.toUpperCase())} maxLength={11} autoComplete="off" />
              </>
            )}

            <p className="flex items-start gap-2 rounded-lg border border-border bg-muted p-3 text-xs text-muted-foreground">
              <CircleAlert size={15} className="mt-0.5 shrink-0" />
              Your full available balance will be reserved while the request is reviewed. Payouts are sent manually after review.
            </p>
            {error && <p className="error-text" role="alert">{error}</p>}
            {success && <p className="text-sm text-primary" role="status">{success}</p>}
            <Button type="submit" className="form-submit w-full" disabled={busy || wallet.loading || settingsLoading || !withdrawalsEnabled || available < minimum}>
              {busy ? 'Sending request…' : `Request withdrawal · ${inr(available)}`}
            </Button>
          </form>
        </section>
      )}

      <section className="mt-6">
        <div className="section-heading"><h2>Pending requests</h2><span className="flex items-center gap-1 text-xs text-muted-foreground"><Clock3 size={14} /> {pendingRequests.length}</span></div>
        {wallet.loading ? (
          <div className="transaction-box"><TransactionListSkeleton rows={2} /></div>
        ) : pendingRequests.length === 0 ? (
          <div className="transaction-box p-4 text-sm text-muted-foreground">No pending withdrawal requests.</div>
        ) : (
          <div className="space-y-2">
            {pendingRequests.map((request) => (
              <div key={request.id} className="transaction-box flex items-center justify-between gap-3 p-4 text-sm">
                <div><strong>{inr(Number(request.amount))}</strong><p className="mt-1 text-xs text-muted-foreground">{new Date(request.created_at).toLocaleString('en-IN')}</p></div>
                <span className="rounded-full bg-muted px-3 py-1 text-xs capitalize text-muted-foreground">Pending review</span>
              </div>
            ))}
          </div>
        )}
      </section>
    </>
  )
}