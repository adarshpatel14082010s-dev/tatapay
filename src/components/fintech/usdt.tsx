import { useEffect, useState } from 'react'
import { Link } from '@tanstack/react-router'
import { ArrowLeft, Check, Copy, Upload, AlertTriangle, Loader2, Sparkles, Coins, ChevronRight } from 'lucide-react'
import { supabase } from '@/integrations/supabase/client'
import { Button } from '@/components/ui/button'
import { useWallet } from '@/hooks/use-wallet'
import { usePlatformSettings } from '@/hooks/use-platform-settings'
import { useUsdtSettings } from '@/hooks/use-usdt-settings'
import { MAX_USDT_DEPOSIT, MIN_USDT_DEPOSIT, applyRateToCents, formatInrCents, formatRateAsPercent, formatUsdtAmount, inrToUsdtDisplay, isValidUsdtDeposit, parseInrCents, usdtToInrCents, type UsdtRate } from '@/lib/usdt'
import { formatOrderCountdown, getOrderSecondsRemaining } from '@/lib/deposit-order'

type Chain = 'trc20' | 'bsc20'
type Order = { orderNo: string; amount: string; inr: string; network: Chain; address: string; createdAt: string; expiresAt: string; bonusRate: string; bonusInr: string }

const CHAINS: { id: Chain; name: string; sub: string; pill: string; iconBg: string }[] = [
  { id: 'trc20', name: 'TRC20', sub: 'USDT-TRON Network', pill: 'TRC20-USDT', iconBg: '#26A17B' },
  { id: 'bsc20', name: 'BSC(BEP20)', sub: 'USDT-BNB Smart Chain', pill: 'BSC-USDT', iconBg: '#F0B90B' },
]

const inr = (value: string | number) => {
  const cents = parseInrCents(String(value))
  return cents === null ? '₹ —' : formatInrCents(cents)
}
const isExpiredOrder = (order: { status: string; proof_path: string; expires_at: string | null }) =>
  order.status === 'pending'
  && !order.proof_path
  && !!order.expires_at
  && Date.parse(order.expires_at) <= Date.now()
const stamp = (d: string) => {
  const x = new Date(d)
  const p = (n: number) => String(n).padStart(2, '0')
  return `${x.getFullYear()}-${p(x.getMonth() + 1)}-${p(x.getDate())} ${p(x.getHours())}:${p(x.getMinutes())}:${p(x.getSeconds())}`
}

export function UsdtPage() {
  const { userId, deposits, refresh: load, loading } = useWallet()
  const { rate, source: rateSource, loading: settingsLoading } = useUsdtSettings()
  const { settings: platformSettings, loading: platformLoading, error: platformError } = usePlatformSettings()
  const [amount, setAmount] = useState('')
  const [chain, setChain] = useState<Chain | null>(null)
  const [order, setOrder] = useState<Order | null>(null)
  const [error, setError] = useState('')
  const [busy, setBusy] = useState(false)

  const minimumAmount = String(platformSettings?.usdt_min_deposit ?? MIN_USDT_DEPOSIT)
  const maximumAmount = String(platformSettings?.usdt_max_deposit ?? MAX_USDT_DEPOSIT)
  const depositsEnabled = !!platformSettings?.usdt_deposits_enabled
  const usdtAddresses: Record<Chain, string> = {
    trc20: platformSettings?.usdt_trc20_address ?? '',
    bsc20: platformSettings?.usdt_bsc20_address ?? '',
  }
  const valid = isValidUsdtDeposit(amount, minimumAmount, maximumAmount)
  const amountInrCents = rate ? usdtToInrCents(amount, rate.inrPerUsdt) : null
  const bonusCents = rate && amountInrCents !== null ? applyRateToCents(amountInrCents, rate.bonusRate) : null

  async function deposit() {
    if (!userId) return
    if (!valid || !chain || !depositsEnabled || platformLoading || platformError) return
    setBusy(true); setError('')
    try {
      const { data, error: rpcError } = await supabase.rpc('create_usdt_order', { _amount: Number(amount.trim()), _network: chain })
      if (rpcError) { setError(rpcError.message); return }
      const row = data?.[0]
      if (!row) { setError('The deposit order could not be created. Please try again.'); return }
      if (row.order_network !== 'trc20' && row.order_network !== 'bsc20') { setError('The server returned an invalid USDT network.'); return }
      setOrder({
        orderNo: row.order_no,
        amount: row.order_amount,
        inr: row.inr_value,
        network: row.order_network,
        address: row.order_address,
        createdAt: row.order_created_at,
        expiresAt: row.order_expires_at,
        bonusRate: row.bonus_rate,
        bonusInr: row.bonus_inr,
      })
      load()
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : 'Could not create the USDT deposit order.')
    } finally {
      setBusy(false)
    }
  }

  if (order) return <OrderView order={order} rate={rate} userId={userId} onBack={() => { setOrder(null); load() }} history={deposits.filter(d => d.payment_method === 'usdt')} />

  const history = deposits.filter(d => d.payment_method === 'usdt')
  return <>
    {error && <p className="error-text" role="alert">{error}</p>}
    {platformError && <p className="error-text" role="alert">{platformError}</p>}
    {!platformError && !depositsEnabled && !platformLoading && <p className="error-text" role="status">USDT deposits are temporarily unavailable.</p>}
    {rateSource === 'default' && <p className="text-xs text-muted-foreground" role="status">Default estimate: ₹115/USDT with a 4.2% bonus while settings load or are unavailable. The server calculates the final order amount.</p>}
    {rateSource === 'cache' && <p className="text-xs text-muted-foreground" role="status">{settingsLoading ? 'Refreshing deposit settings; using the last saved rate for now.' : 'Using the last saved deposit rate.'}</p>}

    <section className="rounded-2xl border border-primary/25 bg-primary/10 p-4 text-[15px] leading-relaxed text-foreground">
      <p><span className="font-bold text-primary">1.</span> Please enter the amount of USDT you would like to use to recharge your balance.</p>
      <p><span className="font-bold text-primary">2.</span> Then click the 'Deposit' button at the bottom.</p>
      <p><span className="font-bold text-primary">3.</span> Follow the payment instructions on the order page to complete the payment.</p>
    </section>
    <p className="mt-3 rounded-xl border border-primary/30 bg-primary/10 px-3 py-2 text-center text-sm text-primary">Supported networks: TRC20 and BSC (BEP20).</p>

    <section className="mt-4 rounded-2xl bg-card border p-4">
      <div className="rounded-xl border border-primary/30 p-3">
        <div className="flex items-center justify-between text-sm">
          <span className="font-semibold">Calculator</span>
          <span className="text-primary">{rate ? `Ratio: 1 USDT = ₹${rate.inrPerUsdt}` : settingsLoading ? 'Loading rate…' : 'Rate unavailable'}</span>
        </div>
        <div className="mt-3 flex items-center gap-3">
          <span className="rounded-lg bg-primary px-3 py-2 text-sm font-bold text-primary-foreground">USDT</span>
          <input className="w-full bg-transparent text-lg outline-none placeholder:text-muted-foreground/70" placeholder="Please Enter A Number" inputMode="decimal" value={amount} onChange={e => setAmount(e.target.value.replace(/[^0-9.]/g, ''))} aria-label="USDT amount" disabled={!depositsEnabled || platformLoading || !!platformError} />
        </div>
        <p className="mt-2 text-xs text-muted-foreground">Deposit limit: {formatUsdtAmount(minimumAmount)}–{formatUsdtAmount(maximumAmount)} USDT</p>
      </div>
      <div className="mt-3 grid grid-cols-2 gap-3">
        <div className="rounded-xl border p-3 text-center">
          <span className="text-sm">Estimated bonus:</span>
          <p className="font-bold text-primary">{!rate ? settingsLoading ? 'Loading…' : 'Unavailable' : valid && bonusCents !== null ? formatInrCents(bonusCents) : '—'}</p>
        </div>
        <div className="rounded-xl border p-3 text-center">
          <span className="text-sm">You will receive:</span>
          <p className="font-bold text-primary">{!rate ? settingsLoading ? 'Loading…' : 'Unavailable' : valid && amountInrCents !== null && bonusCents !== null ? formatInrCents(amountInrCents + bonusCents) : '—'}</p>
        </div>
      </div>

      <h2 className="mt-5 mb-2 font-semibold">Select Chain Type</h2>
      <div className="space-y-2">
        {CHAINS.map(c => <button key={c.id} type="button" onClick={() => setChain(c.id)} className={`flex w-full items-center gap-3 rounded-xl border p-3 text-left transition-colors ${chain === c.id ? 'border-primary bg-primary/5' : 'bg-card'}`}>
          <span className="grid h-9 w-9 shrink-0 place-items-center rounded-full font-bold text-white" style={{ background: c.iconBg }}>{c.id === 'trc20' ? 'T' : '◆'}</span>
          <span className="flex-1"><strong className="block">{c.name}</strong><span className="text-xs text-muted-foreground">{c.sub}</span></span>
          <span className={`h-5 w-5 rounded-full border-2 ${chain === c.id ? 'border-primary bg-primary' : 'border-muted-foreground/40'}`} aria-hidden />
        </button>)}
      </div>
      {chain && !usdtAddresses[chain] && <p className="mt-2 flex items-start gap-2 text-xs text-destructive"><AlertTriangle size={13} className="mt-0.5 shrink-0" /> The {chain === 'bsc20' ? 'BSC(BEP20)' : 'TRC20'} address is being set up. Please do not send funds on this network yet.</p>}
    </section>

    <p className="mt-4 flex items-start gap-2 text-sm text-primary"><AlertTriangle size={16} className="mt-0.5 shrink-0" /> After you complete the transfer, please wait 3–5 minutes for the deposit to arrive after verification.</p>
    <p className="mt-2 flex items-start gap-2 text-sm text-primary"><Sparkles size={16} className="mt-0.5 shrink-0" /> {rate ? `${formatRateAsPercent(rate.bonusRate)} extra on every USDT deposit, credited in INR at 1 USDT = ₹${rate.inrPerUsdt}.` : settingsLoading ? 'Loading exchange rate and bonus…' : 'Exchange rate and bonus are unavailable.'}</p>

    {userId === null && !loading
      ? <Button asChild className="form-submit mt-5"><Link to="/auth">Sign in to deposit</Link></Button>
      : <Button className="form-submit mt-5" onClick={deposit} disabled={!valid || !chain || busy || !usdtAddresses[chain] || platformLoading || !!platformError || !depositsEnabled}>{busy ? 'Creating order…' : 'Deposit'}</Button>}

    <section className="mt-7">
      <div className="section-heading"><h2>USDT deposit history</h2><Link to="/transactions" className="text-primary text-xs">View all</Link></div>
      <div className="space-y-2">
        {userId === null && <p className="text-sm text-muted-foreground">Sign in to see your USDT orders.</p>}
        {userId && history.length === 0 && <p className="text-sm text-muted-foreground">No USDT orders yet</p>}
        {history.map(d => {
          const status = isExpiredOrder(d) ? 'expired' : d.status
          return <div key={d.id} className="rounded-xl bg-card border p-3 flex justify-between text-sm">
            <div><strong>{rate ? `${inrToUsdtDisplay(String(d.amount), rate.inrPerUsdt)} USDT` : '— USDT'}</strong> <span className="text-muted-foreground">({inr(d.amount)})</span><p className="text-xs text-muted-foreground">NO {d.utr} · {d.network === 'bsc20' ? 'BEP20' : 'TRC20'} · {new Date(d.created_at).toLocaleString('en-IN')}</p></div>
            <span className={`capitalize text-xs font-semibold ${status === 'approved' ? 'text-primary' : status === 'rejected' || status === 'expired' ? 'text-destructive' : 'text-muted-foreground'}`}>{status}</span>
          </div>
        })}
      </div>
    </section>
  </>
}

function OrderView({ order, rate, userId, onBack, history }: { order: Order; rate: UsdtRate | null; userId: string | null; onBack: () => void; history: { id: string; utr: string; amount: number; status: string; created_at: string; network: string | null; proof_path: string; expires_at: string | null }[] }) {
  const [txid, setTxid] = useState('')
  const [file, setFile] = useState<File | null>(null)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState('')
  const [done, setDone] = useState(false)
  const [expired, setExpired] = useState(false)
  const [remainingSeconds, setRemainingSeconds] = useState(() => getOrderSecondsRemaining(order.expiresAt))
  const c = CHAINS.find(x => x.id === order.network)!

  useEffect(() => {
    let expiryRequested = false
    const tick = () => {
      const seconds = getOrderSecondsRemaining(order.expiresAt)
      setRemainingSeconds(seconds)
      if (seconds === 0) {
        setExpired(true)
        if (!expiryRequested && !done) {
          expiryRequested = true
          void (async () => {
            try {
              const { error: expiryError } = await supabase.rpc('expire_deposit_order', { _order_no: order.orderNo })
              if (expiryError) setError(expiryError.message)
            } catch (cause) {
              setError(cause instanceof Error ? cause.message : 'Could not mark the USDT order as expired.')
            }
          })()
        }
      }
    }

    tick()
    const timer = window.setInterval(tick, 1000)
    return () => window.clearInterval(timer)
  }, [done, order.expiresAt, order.orderNo])

  async function submit(e: React.FormEvent<HTMLFormElement>) {
    e.preventDefault()
    if (!userId || !order) return
    if (expired || getOrderSecondsRemaining(order.expiresAt) === 0) {
      setExpired(true)
      return setError('This USDT order has expired. Create a new order to continue.')
    }
    if (txid.trim().length < 10) return setError('Enter the transaction hash (TxID) of your USDT transfer.')
    if (!file || !file.size) return setError('Upload the payment screenshot.')
    if (!['image/png', 'image/jpeg', 'image/webp'].includes(file.type) || file.size > 5 * 1024 * 1024) return setError('Screenshot must be a PNG, JPG or WEBP under 5 MB.')
    setBusy(true); setError('')
    const path = `${userId}/${crypto.randomUUID()}.${file.type.split('/')[1]}`
    const up = await supabase.storage.from('deposit-proofs').upload(path, file, { contentType: file.type })
    if (up.error) { setBusy(false); return setError('Could not upload screenshot. Please try again.') }
    const { error: e2 } = await supabase.rpc('submit_deposit_proof', { _order_no: order.orderNo, _txid: txid.trim(), _proof_path: path })
    setBusy(false)
    if (e2) return setError(e2.message)
    setDone(true)
  }

  return <>
    <div className="flex items-center gap-2 pb-1"><Button variant="ghost" size="icon" aria-label="Back to deposit" onClick={onBack}><ArrowLeft /></Button><h1 className="flex-1 text-center text-xl font-bold text-primary pr-9">Order</h1></div>

    <section className="rounded-2xl bg-primary/10 p-3">
      <p className="py-2 text-center text-4xl font-extrabold text-primary tracking-tight">USDT {formatUsdtAmount(order.amount)}</p>
      <div className="rounded-2xl bg-card border p-4">
        <OrderRow label="Address:" value={order.address ? <span>{order.address}</span> : <span className="italic text-muted-foreground">Address will be added soon</span>} copyText={order.address || undefined} disabled={!order.address} />
        <OrderRow label="Type:" value={<span className="flex items-center gap-2 rounded-full px-3 py-1 text-xs font-bold text-white" style={{ background: order.network === 'bsc20' ? '#F0B90B' : '#0E9F6E' }}>{c.id === 'bsc20' ? '◆' : 'T'} {c.pill}</span>} copyText={c.pill} />
        <OrderRow label="Status:" value={done ? 'Proof submitted' : expired ? 'Expired' : 'Pending'} />
        <OrderRow label="CreatedAt:" value={stamp(order.createdAt)} copyText={stamp(order.createdAt)} />
        <OrderRow label="Expires in:" value={expired ? '00:00' : formatOrderCountdown(remainingSeconds)} />
        <OrderRow label="NO:" value={order.orderNo} copyText={order.orderNo} />
      </div>
    </section>

    {order.address
      ? <p className="mt-3 rounded-xl border border-primary/30 bg-primary/10 p-3 flex items-start gap-2 text-sm text-primary"><AlertTriangle size={16} className="mt-0.5 shrink-0" /> Send exactly USDT {formatUsdtAmount(order.amount)} on the {order.network === 'bsc20' ? 'BSC(BEP20)' : 'TRC20'} network to the address above. Funds sent on the wrong network or to another address cannot be recovered.</p>
      : <p className="mt-3 rounded-xl border border-destructive/40 bg-destructive/10 p-3 flex items-start gap-2 text-sm text-destructive"><AlertTriangle size={16} className="mt-0.5 shrink-0" /> The USDT address is being set up. Please do not send any funds until a real address is shown above.</p>}

    {done ? <div className="rounded-xl border border-primary/40 bg-primary/10 p-4 text-sm text-primary"><strong>Proof submitted.</strong> Your deposit will be credited to your balance in INR ({inr(order.inr)} + {formatInrCents(parseInrCents(order.bonusInr) ?? 0n)} at {formatRateAsPercent(order.bonusRate)} extra) after verification.</div> : expired
      ? <><p className="rounded-xl border border-destructive/40 bg-destructive/10 p-4 text-sm text-destructive">This order expired after 15 minutes. Create a new order to continue.</p>{error && <p className="error-text mt-2" role="alert">{error}</p>}</>
      : userId
      ? <section className="mt-4 rounded-2xl bg-card border p-4">
        <h2 className="font-semibold mb-1">Submit payment proof</h2>
        <p className="text-xs text-muted-foreground mb-3">After your transfer, add the TxID and screenshot so your order can be verified.</p>
        <form onSubmit={submit} className="space-y-1">
          <label className="field-label" htmlFor="txid">TxID / Transaction hash</label>
          <input className="form-input" id="txid" value={txid} onChange={e => setTxid(e.target.value)} maxLength={120} required placeholder="Paste your USDT transaction hash" />
          <label className="field-label flex items-center gap-2" htmlFor="proof"><Upload size={14} /> Payment screenshot</label>
          <input id="proof" type="file" accept="image/png,image/jpeg,image/webp" required className="text-xs w-full text-muted-foreground" onChange={e => setFile(e.target.files?.[0] ?? null)} />
          {error && <p className="error-text" role="alert">{error}</p>}
          <Button type="submit" className="form-submit w-full" disabled={busy || expired}>{busy ? 'Submitting…' : 'Submit proof'}</Button>
        </form>
      </section>
      : <Button asChild className="form-submit mt-4"><Link to="/auth">Sign in to continue</Link></Button>}

    <section className="mt-7">
      <div className="section-heading"><h2>USDT deposit history</h2><Link to="/transactions" className="text-primary text-xs">View all</Link></div>
      <div className="space-y-2">
        {history.length === 0 && <p className="text-sm text-muted-foreground">No USDT orders yet</p>}
        {history.map(d => {
          const status = isExpiredOrder(d) ? 'expired' : d.status
          return <div key={d.id} className="rounded-xl bg-card border p-3 flex justify-between text-sm">
            <div><strong>{rate ? `${inrToUsdtDisplay(String(d.amount), rate.inrPerUsdt)} USDT` : '— USDT'}</strong> <span className="text-muted-foreground">({inr(d.amount)})</span><p className="text-xs text-muted-foreground">NO {d.utr} · {d.network === 'bsc20' ? 'BEP20' : 'TRC20'} · {new Date(d.created_at).toLocaleString('en-IN')}</p></div>
            <span className={`capitalize text-xs font-semibold ${status === 'approved' ? 'text-primary' : status === 'rejected' || status === 'expired' ? 'text-destructive' : 'text-muted-foreground'}`}>{status}</span>
          </div>
        })}
      </div>
    </section>
  </>
}

function OrderRow({ label, value, copyText, disabled }: { label: string; value: React.ReactNode; copyText?: string | undefined; disabled?: boolean | undefined }) {
  const [copied, setCopied] = useState(false)
  return <div className="flex items-center justify-between gap-2 border-b border-border/60 py-3 last:border-0">
    <span className="text-sm text-muted-foreground shrink-0">{label}</span>
    <span className="flex items-center gap-1 text-right text-sm font-semibold break-all">
      {value}
      <Button variant="ghost" size="icon" className="h-7 w-7 text-primary" aria-label={disabled ? `Copy ${label} (not available yet)` : `Copy ${label}`} disabled={disabled || !copyText}
        onClick={async () => { if (!copyText) return; try { await navigator.clipboard.writeText(copyText); setCopied(true); setTimeout(() => setCopied(false), 2000) } catch { /* keep manual copy */ } }}>
        {copied ? <Check size={15} /> : <Copy size={15} />}
      </Button>
    </span>
  </div>
}

export function UsdtEntryCard() {
  const { rate } = useUsdtSettings()
  const { settings, loading, error } = usePlatformSettings()
  if (loading || error || !settings?.usdt_deposits_enabled) return null
  return <Link to="/usdt" className="mt-3 flex items-center justify-between rounded-2xl border border-primary/30 bg-primary/10 p-4">
    <span className="flex items-center gap-3 text-primary"><Coins size={22} /><span><strong className="block text-sm">Deposit with USDT</strong><span className="text-xs opacity-80">TRC20 / BEP20{rate ? ` · 1 USDT = ₹${rate.inrPerUsdt}` : ''}</span></span></span>
    <ChevronRight size={18} className="text-primary" />
  </Link>
}
