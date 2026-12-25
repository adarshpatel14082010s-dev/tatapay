import { useEffect, useState } from 'react'
import { Inbox, Check, X, Image as ImageIcon } from 'lucide-react'
import { Button } from '@/components/ui/button'
import { supabase } from '@/integrations/supabase/client'
import { useUsdtSettings } from '@/hooks/use-usdt-settings'
import { applyRateToCents, formatInrCents, formatRateAsPercent, inrToUsdtDisplay, parseInrCents, type UsdtRate } from '@/lib/usdt'

type Row = { id: string; user_id: string; amount: number; bonus: number | null; bonus_rate_snapshot: number | null; utr: string; txid: string | null; payment_method: string; network: string | null; proof_path: string; status: string; created_at: string; receiver_account_id: string | null; order_no: string | null; expires_at: string | null; payer_wallet: string | null; payer_account: string | null }
const inr = (n: number | string) => {
  const cents = parseInrCents(String(n))
  return cents === null ? '₹—' : formatInrCents(cents)
}
const map: Record<string, string> = { Pending: 'pending', Completed: 'approved', Rejected: 'rejected', Cancelled: 'cancelled', Expired: 'expired' }
const bonusInr = (row: Row, rate: UsdtRate | null) => {
  if (row.status === 'approved') return inr(String(row.bonus ?? 0))
  if (row.bonus !== null) return inr(String(row.bonus))
  const amountCents = parseInrCents(String(row.amount))
  const bonusCents = rate && amountCents !== null ? applyRateToCents(amountCents, rate.bonusRate) : null
  return bonusCents === null ? '₹—' : formatInrCents(bonusCents)
}
const bonusPercent = (row: Row, rate: UsdtRate | null) => {
  if (row.bonus_rate_snapshot !== null) return formatRateAsPercent(String(row.bonus_rate_snapshot))
  return rate ? formatRateAsPercent(rate.bonusRate) : '—'
}

export function AdminDeposits({ status, search }: { status: string; search: string }) {
  const { rate, source: rateSource } = useUsdtSettings()
  const [rows, setRows] = useState<Row[]>([])
  const [people, setPeople] = useState<Record<string, { unique_id: string; phone: string | null }>>({})
  const [receivers, setReceivers] = useState<Record<string, string>>({})
  const [proof, setProof] = useState<string | null>(null)
  const [busy, setBusy] = useState<string | null>(null)
  const [error, setError] = useState('')

  async function load() {
    const { error: expiryError } = await supabase.rpc('expire_stale_deposit_orders')
    if (expiryError) { setError(expiryError.message); return }
    let q = supabase.from('deposits').select('*').order('created_at', { ascending: false })
    if (map[status]) q = q.eq('status', map[status])
    const { data, error } = await q
    if (error) { setError(error.message); return }
    setRows((data ?? []).map(r => ({ ...r, amount: Number(r.amount) })))
    const { data: pa } = await supabase.from('payin_accounts').select('id,upi_id')
    if (pa) setReceivers(Object.fromEntries(pa.map(p => [p.id, p.upi_id])))
    const ids = [...new Set((data ?? []).map(r => r.user_id))]
    if (ids.length) {
      const { data: ps } = await supabase.from('profiles').select('id,unique_id,phone').in('id', ids)
      setPeople(Object.fromEntries((ps ?? []).map(p => [p.id, p])))
    }
  }
  useEffect(() => { load() }, [status])

  async function view(path: string) {
    const { data } = await supabase.storage.from('deposit-proofs').createSignedUrl(path, 300)
    if (data) setProof(data.signedUrl)
  }
  async function review(id: string, approve: boolean) {
    setBusy(id); setError('')
    const { error } = await supabase.rpc('review_deposit', { _id: id, _approve: approve })
    setBusy(null)
    if (error) setError(error.message); else load()
  }

  const s = search.trim().toLowerCase()
  const list = rows.filter(r => !s || [people[r.user_id]?.unique_id, people[r.user_id]?.phone, r.utr].some(v => v?.toLowerCase().includes(s)))
  const cols = ['User ID', 'Mobile number', 'Amount', 'Reference / TxID / Order', 'Paid from', 'Paid to', 'Payment proof', 'Timestamp', 'Status', 'Actions']

  return <>
    {error && <p className="text-sm text-destructive mb-3">{error}</p>}
    {rateSource === 'default' && <p className="text-xs text-muted-foreground mb-3">Default USDT estimate: ₹115 with a 4.2% bonus while settings load or are unavailable.</p>}
    <div className="admin-table-scroll"><table className="admin-table"><thead><tr>{cols.map(c => <th key={c}>{c}</th>)}</tr></thead><tbody>
      {list.length === 0 ? <tr><td colSpan={cols.length}><div className="admin-empty"><Inbox size={35} /><h2>No deposit requests</h2><p>New payment proofs will appear here.</p></div></td></tr> :
        list.map(r => <tr key={r.id}>
          <td>{people[r.user_id]?.unique_id ?? '—'}</td>
          <td>{people[r.user_id]?.phone ? '+' + people[r.user_id]!.phone : '—'}</td>
          <td><strong>{inr(r.amount)}</strong>{r.payment_method === 'usdt' && <><br /><small className="text-muted-foreground">≈ {rate ? inrToUsdtDisplay(String(r.amount), rate.inrPerUsdt) : '—'} USDT ({r.network === 'bsc20' ? 'BEP20' : 'TRC20'})</small></>}<br /><small className="text-primary">+{bonusInr(r, rate)} ({bonusPercent(r, rate)})</small></td>
          <td className="break-all">{r.payment_method === 'usdt' ? (r.txid ?? '—') : (r.order_no ?? r.utr)}{r.order_no && <small className="block text-muted-foreground">Order {r.order_no}</small>}</td>
          <td>{r.payer_wallet ? <>{r.payer_wallet}<small className="block break-all text-muted-foreground">{r.payer_account}</small></> : '—'}</td>
          <td>{r.payment_method === 'usdt' ? `USDT · ${r.network === 'bsc20' ? 'BEP20' : 'TRC20'}` : r.receiver_account_id ? (receivers[r.receiver_account_id] ?? '—') : '—'}</td>
          <td>{r.proof_path ? <Button size="sm" variant="outline" onClick={() => view(r.proof_path)}><ImageIcon />View</Button> : '—'}</td>
          <td>{new Date(r.created_at).toLocaleString('en-IN')}</td>
          <td className="capitalize">{r.status === 'pending' && !r.proof_path && r.expires_at && Date.parse(r.expires_at) <= Date.now() ? 'expired' : r.status}</td>
          <td>{r.status === 'pending' && r.proof_path ? <div className="flex gap-2">
            <Button size="sm" disabled={busy === r.id} onClick={() => review(r.id, true)}><Check />Approve</Button>
            <Button size="sm" variant="destructive" disabled={busy === r.id} onClick={() => review(r.id, false)}><X />Reject</Button>
          </div> : r.status === 'pending' ? <span className="text-xs text-muted-foreground">Awaiting payment</span> : '—'}</td>
        </tr>)}
    </tbody></table></div>
    {proof && <div className="fixed inset-0 z-50 bg-foreground/70 flex items-center justify-center p-4" onClick={() => setProof(null)}>
      <img src={proof} alt="Payment proof" className="max-h-[90vh] max-w-full rounded-lg bg-background" />
    </div>}
  </>
}
