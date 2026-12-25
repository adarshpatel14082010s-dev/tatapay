import { useEffect, useState } from 'react'
import { Inbox, Check, X } from 'lucide-react'
import { Button } from '@/components/ui/button'
import { supabase } from '@/integrations/supabase/client'

type Row = { id: string; user_id: string; amount: number; account: string; status: string; created_at: string }
type BankDetails = { account_holder_name: string; account_number: string; ifsc: string }
const inr = (n: number) => '₹' + n.toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 })
const map: Record<string, string> = { Pending: 'pending', Completed: 'approved', Rejected: 'rejected' }

function getBankDetails(account: string): BankDetails | null {
  let value: unknown
  try {
    value = JSON.parse(account)
  } catch {
    return null
  }
  if (typeof value !== 'object' || value === null
    || !('account_holder_name' in value) || typeof value.account_holder_name !== 'string'
    || !('account_number' in value) || typeof value.account_number !== 'string'
    || !('ifsc' in value) || typeof value.ifsc !== 'string') return null
  return {
    account_holder_name: value.account_holder_name,
    account_number: value.account_number,
    ifsc: value.ifsc,
  }
}

export function AdminWithdrawals({ status, search }: { status: string; search: string }) {
  const [rows, setRows] = useState<Row[]>([])
  const [people, setPeople] = useState<Record<string, { unique_id: string; phone: string | null }>>({})
  const [payoutAmounts, setPayoutAmounts] = useState<Record<string, string>>({})
  const [busy, setBusy] = useState<string | null>(null)
  const [error, setError] = useState('')

  async function load() {
    let q = supabase.from('withdrawals').select('*').order('created_at', { ascending: false })
    if (map[status]) q = q.eq('status', map[status])
    const { data, error } = await q
    if (error) { setError(error.message); return }
    setRows((data ?? []).map(r => ({ ...r, amount: Number(r.amount) })))
    setPayoutAmounts(current => {
      const next = { ...current }
      for (const row of data ?? []) {
        if (row.status === 'pending' && next[row.id] === undefined) next[row.id] = ''
      }
      return next
    })
    const ids = [...new Set((data ?? []).map(r => r.user_id))]
    if (ids.length) {
      const { data: ps } = await supabase.from('profiles').select('id,unique_id,phone').in('id', ids)
      setPeople(Object.fromEntries((ps ?? []).map(p => [p.id, p])))
    }
  }
  useEffect(() => { load() }, [status])

  async function review(id: string, approve: boolean, amount?: number) {
    const request = rows.find(row => row.id === id)
    let amountToApprove: number | null = null
    if (approve) {
      if (!request || amount === undefined || !Number.isFinite(amount) || amount <= 0 || amount > request.amount) {
        setError('Enter a payout amount greater than zero and no more than the reserved amount.')
        return
      }
      if (!confirm(`Have you sent ${inr(amount)} to the payout details shown? Approve only after paying.`)) return
      amountToApprove = amount
    }
    setBusy(id); setError('')
    const { error } = await supabase.rpc('review_withdrawal', { _id: id, _approve: approve, _amount: amountToApprove ?? 0 })
    setBusy(null)
    if (error) setError(error.message); else load()
  }

  const s = search.trim().toLowerCase()
  const list = rows.filter(r => !s || [people[r.user_id]?.unique_id, people[r.user_id]?.phone, r.account].some(v => v?.toLowerCase().includes(s)))
  const cols = ['User ID', 'Mobile number', 'Reserved / paid amount', 'Payout details', 'Timestamp', 'Status', 'Actions']

  return <>
    {error && <p className="text-sm text-destructive mb-3">{error}</p>}
    <div className="admin-table-scroll"><table className="admin-table"><thead><tr>{cols.map(c => <th key={c}>{c}</th>)}</tr></thead><tbody>
      {list.length === 0 ? <tr><td colSpan={cols.length}><div className="admin-empty"><Inbox size={35} /><h2>No withdrawal requests</h2><p>New payout requests will appear here.</p></div></td></tr> :
        list.map(r => <tr key={r.id}>
          <td>{people[r.user_id]?.unique_id ?? '—'}</td>
          <td>{people[r.user_id]?.phone ? '+' + people[r.user_id]?.phone : '—'}</td>
          <td><strong>{inr(r.amount)}</strong></td>
          <td>{(() => {
            const bank = getBankDetails(r.account)
            return bank ? <div className="text-xs"><strong>{bank.account_holder_name}</strong><p>A/c: {bank.account_number}</p><p>IFSC: {bank.ifsc}</p></div> : <span className="break-all">{r.account}</span>
          })()}</td>
          <td>{new Date(r.created_at).toLocaleString('en-IN')}</td>
          <td className="capitalize">{r.status}</td>
          <td>{r.status === 'pending' ? <div className="flex min-w-36 flex-col gap-2">
            <label className="text-xs">Payout amount (max {inr(r.amount)})
              <input className="form-input mt-1" type="number" min="0.01" max={r.amount} step="0.01" value={payoutAmounts[r.id] ?? ''} onChange={event => setPayoutAmounts(current => ({ ...current, [r.id]: event.target.value }))} />
            </label>
            <Button size="sm" disabled={busy === r.id} onClick={() => review(r.id, true, Number(payoutAmounts[r.id]))}><Check />Approve payout</Button>
            <Button size="sm" variant="destructive" disabled={busy === r.id} onClick={() => review(r.id, false)}><X />Reject</Button>
          </div> : '—'}</td>
        </tr>)}
    </tbody></table></div>
  </>
}
