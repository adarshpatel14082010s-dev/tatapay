import { useEffect, useState } from 'react'
import { Inbox, Plus, PauseCircle, PlayCircle } from 'lucide-react'
import { Button } from '@/components/ui/button'
import { supabase } from '@/integrations/supabase/client'

type Payin = { id: string; upi_id: string; payee_name: string; is_active: boolean; created_at: string }

export function AdminPayins({ search }: { search: string }) {
  const [rows, setRows] = useState<Payin[]>([])
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState('')

  async function load() {
    const { data, error } = await supabase.from('payin_accounts').select('*').order('created_at', { ascending: false })
    if (error) { setError(error.message); return }
    setRows(data ?? [])
  }
  useEffect(() => { load() }, [])

  async function add(e: React.FormEvent<HTMLFormElement>) {
    e.preventDefault(); setBusy(true); setError('')
    const f = new FormData(e.currentTarget)
    const upi = String(f.get('upi_id') ?? '').trim()
    const name = String(f.get('payee_name') ?? '').trim()
    if (!/^[\w.\-]{2,}@[a-zA-Z]{2,}$/.test(upi)) { setBusy(false); return setError('Enter a valid UPI ID, for example name@bank.') }
    const { error: err } = await supabase.from('payin_accounts').insert({ upi_id: upi, payee_name: name || 'Payment receiver' })
    setBusy(false)
    if (err) setError(err.message)
    else { (e.target as HTMLFormElement).reset(); load() }
  }

  async function toggle(id: string, active: boolean) {
    setError('')
    const { error } = await supabase.from('payin_accounts').update({ is_active: !active }).eq('id', id)
    if (error) setError(error.message); else load()
  }

  const s = search.trim().toLowerCase()
  const list = rows.filter(r => !s || r.upi_id.toLowerCase().includes(s) || r.payee_name.toLowerCase().includes(s))
  const cols = ['Receiver name', 'UPI ID', 'Added on', 'Status', 'Actions']

  return <>
    {error && <p className="text-sm text-destructive mb-3">{error}</p>}
    <form onSubmit={add} className="mb-4 flex flex-wrap items-center gap-2">
      <input className="form-input flex-1 min-w-[220px]" name="upi_id" maxLength={100} required placeholder="Receiver UPI ID, e.g. name@bank" aria-label="Receiver UPI ID" />
      <input className="form-input flex-1 min-w-[160px]" name="payee_name" maxLength={60} placeholder="Receiver name" aria-label="Receiver name" />
      <Button type="submit" disabled={busy}><Plus />Add receiver</Button>
    </form>
    <div className="admin-table-scroll"><table className="admin-table"><thead><tr>{cols.map(c => <th key={c}>{c}</th>)}</tr></thead><tbody>
      {list.length === 0 ? <tr><td colSpan={cols.length}><div className="admin-empty"><Inbox size={35} /><h2>No payment receivers</h2><p>Add a UPI ID above — deposits route to active receivers only.</p></div></td></tr> :
        list.map(r => <tr key={r.id}>
          <td><strong>{r.payee_name}</strong></td>
          <td>{r.upi_id}</td>
          <td>{new Date(r.created_at).toLocaleString('en-IN')}</td>
          <td className={r.is_active ? 'text-primary font-semibold' : 'text-muted-foreground'}>{r.is_active ? 'Active' : 'Paused'}</td>
          <td>{r.is_active
            ? <Button size="sm" variant="outline" onClick={() => toggle(r.id, true)}><PauseCircle />Pause</Button>
            : <Button size="sm" onClick={() => toggle(r.id, false)}><PlayCircle />Activate</Button>}</td>
        </tr>)}
    </tbody></table></div>
  </>
}
