import { useCallback, useEffect, useMemo, useRef, useState } from 'react'
import { useWallet } from '@/hooks/use-wallet'
import { usePlatformSettings } from '@/hooks/use-platform-settings'
import { defaultPlatformSettings } from '@/lib/platform-settings'
import { Link } from '@tanstack/react-router'
import { ArrowLeft, ChevronRight, Copy, Upload, Sparkles, AlertTriangle, RefreshCw, Loader2 } from 'lucide-react'
import { supabase } from '@/lib/db'
import { Button } from '@/components/ui/button'
import { Dialog, DialogContent, DialogTitle, DialogDescription } from '@/components/ui/dialog'
import { UsdtEntryCard } from './usdt'
import { createUpiPaymentUrl } from '@/lib/upi'
import { formatOrderCountdown, getOrderSecondsRemaining } from '@/lib/deposit-order'

const inr = (n: number) => `₹ ${n.toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}`
const rnd = (min: number, max: number) => Math.floor(Math.random() * (max - min + 1)) + min

function buildRanges(min: number, max: number) {
  const ranges = [{ label: 'Top Picks', min, max }]
  const width = Math.ceil((max - min + 1) / 4)
  for (let index = 0; index < 4; index++) {
    const start = min + width * index
    const end = Math.min(max, start + width - 1)
    if (start <= end) ranges.push({ label: `${start}-${end}`, min: start, max: end })
  }
  return ranges
}

function shuffle(values: number[]) {
  const shuffled = [...values]
  for (let index = shuffled.length - 1; index > 0; index--) {
    const swapIndex = rnd(0, index)
    const current = shuffled[index]!
    shuffled[index] = shuffled[swapIndex]!
    shuffled[swapIndex] = current
  }
  return shuffled
}

function makeOrders(ranges: ReturnType<typeof buildRanges>, previous: number[]) {
  return shuffle(ranges.slice(1).flatMap(r => {
    const firstRoundAmount = Math.ceil(r.min / 100) * 100
    const lastRoundAmount = Math.floor(r.max / 100) * 100
    const previousInRange = previous.filter(amount =>
      amount >= r.min
      && amount <= r.max
      && amount % 100 === 0
    )
    const count = rnd(2, 5)
    const retained = shuffle(previousInRange).slice(0, rnd(0, Math.min(count, previousInRange.length)))
    const roundAmountCount = lastRoundAmount >= firstRoundAmount
      ? Math.floor((lastRoundAmount - firstRoundAmount) / 100) + 1
      : 0
    const generated = Array.from({ length: count - retained.length }, () => {
      if (roundAmountCount === 0) return r.min
      if (r.min <= 100 && r.max >= 100 && rnd(1, 100) <= 70) return 100
      const roundIndex = rnd(0, roundAmountCount - 1)
      return firstRoundAmount + roundIndex * 100
    })
    return [...retained, ...generated]
  }))
}

export function DepositPage() {
  const [orders, setOrders] = useState<number[]>([])
  const [refreshingOrders, setRefreshingOrders] = useState(true)
  const [range, setRange] = useState(0)
  const [selected, setSelected] = useState<number | null>(null)
  const refreshTimer = useRef<number | null>(null)
  const { userId, deposits, balance, reward, pendingDeposits: pending, loading, error, refresh: load } = useWallet()
  const { settings, loading: settingsLoading, error: settingsError } = usePlatformSettings()
  const minDeposit = settings?.inr_min_deposit ?? defaultPlatformSettings.inr_min_deposit
  const maxDeposit = settings?.inr_max_deposit ?? defaultPlatformSettings.inr_max_deposit
  const ranges = useMemo(() => buildRanges(minDeposit, maxDeposit), [minDeposit, maxDeposit])
  const bonusRate = settings?.inr_bonus_rate ?? 0.06
  const firstDepositBonusTiers = settings?.first_deposit_bonus_tiers ?? defaultPlatformSettings.first_deposit_bonus_tiers
  const secondDepositBonusTiers = settings?.second_deposit_bonus_tiers ?? defaultPlatformSettings.second_deposit_bonus_tiers
  const depositsEnabled = !!settings?.inr_deposits_enabled
  const refreshOrders = useCallback(() => {
    setRefreshingOrders(true)
    if (refreshTimer.current !== null) window.clearTimeout(refreshTimer.current)
    refreshTimer.current = window.setTimeout(() => {
      setOrders(current => makeOrders(ranges, current))
      setRefreshingOrders(false)
      refreshTimer.current = null
    }, rnd(1000, 2000))
  }, [ranges])
  useEffect(() => {
    setRange(0)
    refreshOrders()
    return () => {
      if (refreshTimer.current !== null) window.clearTimeout(refreshTimer.current)
      refreshTimer.current = null
    }
  }, [refreshOrders])

  const r = ranges[range] ?? ranges[0]!
  const shown = useMemo(() => orders.filter(a => a >= r.min && a <= r.max), [orders, r])
  const activeOrder = deposits.find(d => d.payment_method === 'upi'
    && d.status === 'pending'
    && !!d.order_no
    && !d.proof_path
    && !!d.expires_at
    && Date.parse(d.expires_at) > Date.now())

  return <>
    {error && <p className="error-text" role="alert">{error}</p>}
    <section className="rounded-3xl bg-primary text-primary-foreground p-5 shadow-lg">
      <p className="text-lg opacity-90">Cashback</p>
      <p className="text-5xl font-bold mb-4">{(bonusRate * 100).toLocaleString('en-IN')}%</p>
      <div className="grid grid-cols-2 gap-3">
        <div className="row-span-2 rounded-xl bg-background/15 border border-background/25 p-3 flex flex-col"><span className="text-xs opacity-80">Balance</span><strong className="m-auto text-xl">{loading ? '…' : inr(balance)}</strong></div>
        <div className="rounded-xl bg-background/15 border border-background/25 p-3 text-center"><span className="text-xs opacity-80 block text-left">Reward</span><strong>{inr(reward)}</strong></div>
        <div className="rounded-xl bg-background/15 border border-background/25 p-3 text-center"><span className="text-xs opacity-80 block text-left">Pending</span><strong>{inr(pending)}</strong></div>
      </div>
    </section>
    <section className="mt-3 space-y-2 rounded-xl border border-primary/30 bg-primary/10 p-3 text-center text-sm text-primary">
      <p className="flex items-center justify-center gap-1"><Sparkles size={15} /> {(bonusRate * 100).toLocaleString('en-IN')}% cashback on every INR deposit</p>
      <p><strong>1st approved INR deposit bonus:</strong> {firstDepositBonusTiers.slice().sort((a, b) => a.minimum - b.minimum).map(tier => `₹${tier.minimum.toLocaleString('en-IN')}+ → ₹${tier.bonus.toLocaleString('en-IN')}`).join(' · ')}</p>
      <p><strong>2nd approved INR deposit bonus:</strong> {secondDepositBonusTiers.slice().sort((a, b) => a.minimum - b.minimum).map(tier => `₹${tier.minimum.toLocaleString('en-IN')}+ → ₹${tier.bonus.toLocaleString('en-IN')}`).join(' · ')}</p>
      <p className="text-xs">Cashback and tier bonuses are credited only after payment is verified and approved.</p>
    </section>
    <UsdtEntryCard />
    <p className="text-center text-primary text-sm my-3 flex items-start justify-center gap-1"><AlertTriangle size={15} className="mt-0.5 shrink-0" /> UPI payments supported. Please use Freecharge, Mobikwik, Paytm or MoneyView for payment.</p>

    {activeOrder && <Button variant="outline" className="mb-3 w-full" onClick={() => setSelected(Number(activeOrder.amount))}>Resume active order · {inr(activeOrder.amount)}</Button>}
    {settingsError && <p className="error-text" role="alert">{settingsError}</p>}
    {!settingsError && !depositsEnabled && !settingsLoading && <p className="mb-3 text-center text-sm text-muted-foreground">INR deposits are temporarily unavailable.</p>}
    <p className="mb-2 text-center text-xs text-muted-foreground">Deposit limit: ₹{minDeposit.toLocaleString('en-IN')}–₹{maxDeposit.toLocaleString('en-IN')}</p>
    <div className="flex gap-2 overflow-x-auto pb-2 -mx-1 px-1">
      {ranges.map((x, i) => <Button key={x.label} size="sm" variant={range === i ? 'default' : 'secondary'} className="rounded-full shrink-0" onClick={() => setRange(i)}>{x.label}</Button>)}
      <Button size="icon" variant="ghost" className="shrink-0" aria-label="Refresh available amounts" disabled={refreshingOrders} onClick={refreshOrders}>{refreshingOrders ? <Loader2 className="animate-spin" size={16} /> : <RefreshCw size={16} />}</Button>
    </div>

    <div className="space-y-3 mt-2">
      {refreshingOrders && shown.length === 0 && <p className="text-center text-sm text-muted-foreground py-6">Checking available amounts…</p>}
      {!refreshingOrders && shown.length === 0 && <p className="text-center text-sm text-muted-foreground py-6">No available amounts in this range. Tap refresh to check again.</p>}
      {shown.map((a, i) => <div key={`${a}-${i}`} className="rounded-2xl bg-card border p-4 flex items-center justify-between">
        <div>
          <p className="text-primary font-bold text-xl">INR</p>
          <p className="text-sm text-muted-foreground">Amount: <span className="text-primary font-semibold">₹ {a}</span></p>
          <p className="text-sm">{(bonusRate * 100).toLocaleString('en-IN')}% cashback: <span className="text-destructive font-semibold">+{(a * bonusRate).toFixed(2)}</span></p>
        </div>
        <Button className="rounded-full" disabled={refreshingOrders || settingsLoading || !!settingsError || !depositsEnabled} onClick={() => setSelected(a)}>Claim</Button>
      </div>)}
    </div>

    <section className="mt-7">
      <div className="section-heading"><h2>Deposit history</h2><Link to="/transactions" className="text-primary text-xs">View all</Link></div>
      <div className="space-y-2">
        {!loading && userId === null && <p className="text-sm text-muted-foreground">Sign in to see your deposits.</p>}
        {userId && deposits.length === 0 && <p className="text-sm text-muted-foreground">No deposit transactions yet</p>}
        {deposits.map(d => <div key={d.id} className="rounded-xl bg-card border p-3 flex justify-between text-sm">
          <div><strong>{inr(d.amount)}</strong> {d.status === 'approved' && <span className="text-primary">+{inr(d.bonus ?? 0)}</span>}<p className="text-xs text-muted-foreground">Order {d.order_no ?? d.utr} · {new Date(d.created_at).toLocaleString('en-IN')}</p></div>
          <span className={`capitalize text-xs font-semibold ${d.status === 'approved' ? 'text-primary' : d.status === 'rejected' ? 'text-destructive' : 'text-muted-foreground'}`}>{d.status}</span>
        </div>)}
      </div>
    </section>

    <OrderDialog amount={selected} userId={userId} authLoading={loading} onClose={() => setSelected(null)} onDone={load} />
  </>
}

type WalletName = 'Freecharge' | 'Mobikwik' | 'Paytm' | 'MoneyView'
type Order = {
  upi: string
  name: string
  amount: number
  orderNo: string
  payerWallet: WalletName
  createdAt: string
  expiresAt: string
  status: 'pending' | 'cancelled' | 'expired'
  proofSubmitted: boolean
}

const WALLETS: WalletName[] = ['Freecharge', 'Mobikwik', 'Paytm', 'MoneyView']
const isWalletName = (value: string): value is WalletName => WALLETS.some(wallet => wallet === value)

function OrderDialog({ amount, userId, authLoading, onClose, onDone }: { amount: number | null; userId: string | null | undefined; authLoading: boolean; onClose: () => void; onDone: () => void }) {
  const [error, setError] = useState('')
  const [busy, setBusy] = useState(false)
  const [order, setOrder] = useState<Order | null>(null)
  const [activeOrders, setActiveOrders] = useState<Order[]>([])
  const [orderError, setOrderError] = useState('')
  const [orderLoading, setOrderLoading] = useState(false)
  const [payerWallet, setPayerWallet] = useState<WalletName>('Freecharge')
  const [remainingSeconds, setRemainingSeconds] = useState(0)
  const proofInput = useRef<HTMLInputElement>(null)

  useEffect(() => {
    setError('')
    setBusy(false)
    setOrder(null)
    setActiveOrders([])
    setOrderError('')
    setPayerWallet('Freecharge')
    if (amount === null || !userId) return
    let alive = true
    setOrderLoading(true)
    void (async () => {
      try {
        const { data, error } = await supabase.rpc('get_active_deposit_order')
        if (!alive) return
        if (error) {
          setOrderError(error.message)
          return
        }
        const orders: Order[] = []
        for (const row of data ?? []) {
          if (typeof row.order_payer_wallet !== 'string' || !isWalletName(row.order_payer_wallet)) {
            setOrderError('The active order has an invalid payment wallet. Please contact support.')
            return
          }
          orders.push({
            upi: row.order_upi_id,
            name: row.order_payee_name,
            amount: Number(row.order_amount),
            orderNo: row.order_no,
            payerWallet: row.order_payer_wallet,
            createdAt: row.order_created_at,
            expiresAt: row.order_expires_at,
            status: 'pending',
            proofSubmitted: false,
          })
        }
        setActiveOrders(orders)
        if (orders[0]) setOrder(orders[0])
      } catch (cause) {
        if (alive) setOrderError(cause instanceof Error ? cause.message : 'Could not load the active order.')
      } finally {
        if (alive) setOrderLoading(false)
      }
    })()
    return () => { alive = false }
  }, [amount, userId])

  useEffect(() => {
    if (!order || order.proofSubmitted || order.status !== 'pending') return
    let expiring = false
    const tick = () => {
      const seconds = getOrderSecondsRemaining(order.expiresAt)
      setRemainingSeconds(seconds)
      if (seconds === 0 && !expiring) {
        expiring = true
        setOrder(current => current ? { ...current, status: 'expired' } : current)
        setActiveOrders(current => current.filter(active => active.orderNo !== order.orderNo))
        supabase.rpc('expire_deposit_order', { _order_no: order.orderNo }).then(({ error }) => {
          if (error) setError(error.message)
          else onDone()
        })
      }
    }
    tick()
    const timer = window.setInterval(tick, 1000)
    return () => window.clearInterval(timer)
  }, [order, onDone])

  async function createOrder(e: React.FormEvent<HTMLFormElement>) {
    e.preventDefault()
    if (amount === null || !userId) return
    setOrderLoading(true)
    setError('')
    setOrderError('')
    try {
      const { data, error } = await supabase.rpc('create_deposit_order', {
        _amount: amount,
        _payer_wallet: payerWallet,
        _payer_account: '',
      })
      if (error) {
        setOrderError(error.message)
        return
      }
      const row = data?.[0]
      if (!row) {
        setOrderError('The order could not be created. Please try again.')
        return
      }
      if (!isWalletName(row.order_payer_wallet)) {
        setOrderError('The server returned an invalid payment wallet.')
        return
      }
      const newOrder: Order = {
        upi: row.order_upi_id,
        name: row.order_payee_name,
        amount: Number(row.order_amount),
        orderNo: row.order_no,
        payerWallet: row.order_payer_wallet,
        createdAt: row.order_created_at,
        expiresAt: row.order_expires_at,
        status: 'pending',
        proofSubmitted: false,
      }
      setOrder(newOrder)
      setActiveOrders(current => [newOrder, ...current.filter(active => active.orderNo !== newOrder.orderNo)].slice(0, 3))
      onDone()
    } catch (cause) {
      setOrderError(cause instanceof Error ? cause.message : 'Could not create the order.')
    } finally {
      setOrderLoading(false)
    }
  }

  async function submitProof(file: File) {
    if (!userId || !order || order.status !== 'pending' || order.proofSubmitted) return
    if (!file.size) return setError('Upload the payment screenshot.')
    if (!['image/png', 'image/jpeg', 'image/webp'].includes(file.type) || file.size > 5 * 1024 * 1024) return setError('Screenshot must be a PNG, JPG or WEBP under 5 MB.')
    setBusy(true); setError('')
    const path = `${userId}/${crypto.randomUUID()}.${file.type.split('/')[1]}`
    const up = await supabase.storage.from('deposit-proofs').upload(path, file, { contentType: file.type })
    if (up.error) { setBusy(false); return setError('Could not upload screenshot. Please try again.') }
    const { error: submitError } = await supabase.rpc('submit_inr_deposit_proof', {
      _order_no: order.orderNo,
      _proof_path: path,
    })
    setBusy(false)
    if (submitError) return setError(submitError.message)
    setOrder({ ...order, proofSubmitted: true })
    setActiveOrders(current => current.filter(active => active.orderNo !== order.orderNo))
    setError('')
    onDone()
  }

  async function cancelOrder() {
    if (!order || order.status !== 'pending' || order.proofSubmitted) return
    setBusy(true)
    setError('')
    const { error } = await supabase.rpc('cancel_deposit_order', { _order_no: order.orderNo })
    setBusy(false)
    if (error) return setError(error.message)
    setOrder({ ...order, status: 'cancelled' })
    setActiveOrders(current => current.filter(active => active.orderNo !== order.orderNo))
    onDone()
  }

  async function copyValue(value: string) {
    try {
      await navigator.clipboard.writeText(value)
    } catch {
      setError('Could not copy. Please select and copy the value manually.')
    }
  }

  const expiryLabel = formatOrderCountdown(remainingSeconds)

  return <Dialog open={amount !== null} onOpenChange={v => { if (!v) onClose() }}>
    <DialogContent className="deposit-order-dialog max-h-[100dvh] h-[100dvh] w-screen max-w-none gap-0 overflow-y-auto rounded-none border-0 bg-[#f3f6fc] p-0 sm:h-auto sm:max-h-[94dvh] sm:max-w-lg sm:rounded-xl">
      <div className="deposit-order-header flex h-16 shrink-0 items-center gap-2 bg-white px-4">
        <Button type="button" variant="ghost" size="icon" aria-label="Back to deposits" onClick={onClose}><ArrowLeft /></Button>
        <DialogTitle className="flex-1 text-center text-xl font-bold text-primary">Order</DialogTitle>
        <span className="w-10" aria-hidden />
      </div>
      <DialogDescription className="sr-only">Pay your INR deposit to the assigned receiver and submit payment proof.</DialogDescription>
      {activeOrders.length > 0 && <div className="mx-4 mt-3 rounded-xl border bg-white p-3">
        <p className="mb-2 text-xs font-semibold text-muted-foreground">Active INR orders ({activeOrders.length}/3)</p>
        <div className="flex flex-wrap gap-2">
          {activeOrders.map(active => <Button key={active.orderNo} type="button" size="sm" variant={order?.orderNo === active.orderNo ? 'default' : 'outline'} onClick={() => { setOrder(active); setOrderError('') }}>
            ₹{active.amount} · {formatOrderCountdown(getOrderSecondsRemaining(active.expiresAt))}
          </Button>)}
        </div>
      </div>}
      {authLoading && !userId
        ? <p className="flex items-center justify-center gap-2 py-8 text-center text-sm text-muted-foreground"><Loader2 size={15} className="animate-spin" /> Checking your sign-in…</p>
        : userId === null ? <Button asChild><Link to="/auth">Sign in to continue</Link></Button>
        : orderError ? <>
          <div className="deposit-order-body p-4">
            <div className="rounded-xl border border-destructive/40 bg-destructive/10 p-4 text-sm text-destructive" role="alert"><strong>Order unavailable.</strong> {orderError}</div>
            <Button variant="secondary" className="mt-4 w-full" onClick={onClose}>Close</Button>
          </div>
        </> : orderLoading && !order
          ? <p className="flex items-center justify-center gap-2 py-8 text-center text-sm text-muted-foreground"><Loader2 size={15} className="animate-spin" /> Checking for an active order…</p>
          : order ? <div className="deposit-order-body">
            <div role="note" aria-label="Payment instructions" className="mx-4 mt-4 rounded-2xl border border-amber-300 bg-gradient-to-br from-amber-50 to-orange-50 p-4 text-amber-950 shadow-sm">
              <div className="flex items-start gap-3">
                <AlertTriangle size={20} className="mt-0.5 shrink-0 text-amber-600" />
                <div>
                  <p className="font-semibold">Payment instructions</p>
                  <p className="mt-1 text-sm leading-5">
                    If the payment app does not open or payment fails, copy the UPI ID below and
                    pay using your UPI app. Verify the payee name and amount first. If your app
                    shows a risk or fraud warning, do not proceed.
                  </p>
                </div>
              </div>
            </div>
            <section className="deposit-order-summary mx-4 mt-4 rounded-3xl px-4 pb-7 pt-3 text-center">
              <p className="text-4xl font-extrabold tracking-tight text-primary">INR <span className="text-foreground">{inr(order.amount).replace('₹ ', '')}</span></p>
              <p className="mt-2 inline-flex rounded-full border border-[#e7e5d9] bg-white/80 px-4 py-1 text-sm">
                <span className="text-[#aaa17c]">Expire:</span><strong className="ml-2 tabular-nums">{order.proofSubmitted ? '—' : expiryLabel}</strong>
              </p>
              <p className="mt-5 text-sm leading-6 text-[#df873b]">Notice: If you have already paid, please wait patiently for the transaction review. Please do not cancel the order.</p>
            </section>
            <section className="deposit-order-card relative -mt-3 mx-4 rounded-3xl bg-white px-4 pb-4 pt-3 shadow-sm">
              <OrderInfoRow label="Payee UPI" value={order.upi} onCopy={() => { void copyValue(order.upi) }} />
              <OrderInfoRow label="Payee Name" value={order.name} onCopy={() => { void copyValue(order.name) }} />
              <OrderInfoRow label="Type" value="UPI" onCopy={() => { void copyValue('UPI') }} />
              <OrderInfoRow label="Paying Wallet" value={order.payerWallet} onCopy={() => { void copyValue(order.payerWallet) }} />
              <div className="deposit-order-row">
                <span className="shrink-0 text-muted-foreground">Status:</span>
                <span className="flex items-center gap-2 font-semibold">
                  {order.proofSubmitted ? 'Pending review' : order.status === 'pending' ? 'Pending' : order.status}
                  {order.status === 'pending' && !order.proofSubmitted && <Button type="button" variant="outline" size="sm" className="rounded-full border-[#c6e2d9] text-primary" disabled={busy} onClick={cancelOrder}>Cancel</Button>}
                </span>
              </div>
              <OrderInfoRow label="NO." value={order.orderNo} onCopy={() => { void copyValue(order.orderNo) }} />
              {order.status === 'pending' && !order.proofSubmitted
                ? <div className="mt-3 space-y-2">
                  <input
                    ref={proofInput}
                    id="proof"
                    type="file"
                    accept="image/png,image/jpeg,image/webp"
                    hidden
                    onChange={event => {
                      const file = event.target.files?.[0]
                      if (file) void submitProof(file)
                      event.currentTarget.value = ''
                    }}
                  />
                  <button type="button" className="deposit-voucher-label w-full" disabled={busy} onClick={() => proofInput.current?.click()}>
                    <Upload size={15} /> {busy ? 'Uploading…' : 'Upload screenshot'} <ChevronRight size={20} />
                  </button>
                  {error && <p className="error-text" role="alert">{error}</p>}
                  <p className="text-center text-xs leading-5 text-destructive">Please upload the correct transaction proof immediately after payment, otherwise the recharge may fail.</p>
                </div>
                : null}
            </section>
            {order.status === 'pending' && !order.proofSubmitted
              ? <div className="px-8 pb-6 pt-4">
                <Button type="button" className="deposit-go-pay w-full rounded-full" disabled={busy} onClick={() => { window.location.href = createUpiPaymentUrl({ payeeAddress: order.upi, amount: order.amount }) }}>go pay</Button>
                <Button type="button" variant="outline" className="mt-2 w-full rounded-full" disabled={busy} onClick={() => { setOrder(null); setError(''); setOrderError('') }}>Create another order</Button>
              </div>
              : <div className="p-5 text-center text-sm">
                {order.proofSubmitted ? <p className="text-primary">Payment proof submitted. Your deposit will be credited after verification.</p> : <p className="text-muted-foreground">This order is {order.status}. Create a new order to pay.</p>}
                {error && <p className="error-text mt-2" role="alert">{error}</p>}
                <Button type="button" variant="secondary" className="mt-3 w-full" onClick={onClose}>Close</Button>
              </div>}
          </div>
          : <section className="deposit-order-body rounded-2xl bg-card p-4">
            <p className="mb-3 text-sm text-muted-foreground">Choose your payment app. The assigned payee UPI will appear on the next screen.</p>
            <form onSubmit={createOrder} className="space-y-2">
              <p className="text-sm text-muted-foreground">Your assigned payee UPI will appear after you continue. No payer account details are needed.</p>
              <label className="field-label" htmlFor="payer-wallet">Payment app</label>
              <select id="payer-wallet" className="form-input" value={payerWallet} onChange={e => setPayerWallet(e.target.value as WalletName)}>
                {WALLETS.map(wallet => <option key={wallet} value={wallet}>{wallet}</option>)}
              </select>
              {error && <p className="error-text" role="alert">{error}</p>}
              <Button type="submit" className="form-submit w-full" disabled={orderLoading || busy}>{orderLoading ? 'Getting payee details…' : `Continue to payment · ₹${amount}`}</Button>
            </form>
          </section>}
    </DialogContent>
  </Dialog>
}

function OrderInfoRow({ label, value, onCopy }: { label: string; value: string; onCopy?: () => void }) {
  return <div className="deposit-order-row">
    <span className="shrink-0 text-muted-foreground">{label}:</span>
    <span className="flex min-w-0 items-center gap-1 text-right">
      <span className="break-all">{value}</span>
      {onCopy && <Button type="button" variant="ghost" size="icon" className="h-8 w-8 shrink-0 text-primary" aria-label={`Copy ${label}`} onClick={() => { onCopy() }}><Copy size={16} /></Button>}
    </span>
  </div>
}
