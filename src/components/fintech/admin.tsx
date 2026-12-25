import { useEffect, useRef, useState } from 'react'
import { supabase } from '@/integrations/supabase/client'
import { AdminDeposits } from './admin-deposits'
import { AdminWithdrawals } from './admin-withdrawals'
import { AdminPayins } from './admin-payins'
import { Link } from '@tanstack/react-router'
import { LayoutDashboard, ArrowDownLeft, ArrowUpRight, UsersRound, Landmark, ArrowLeft, ShieldCheck, Search, PanelLeftClose, PanelLeftOpen, Inbox, Settings } from 'lucide-react'
import { Button } from '@/components/ui/button'
import { toast } from 'sonner'
import logo from '@/assets/tatapay-logo.png'
import { AdminSettings } from './admin-settings'
import { AdminWalletCredits } from './admin-wallet-credits'
import { AdminOverviewMetrics } from './admin-overview-metrics'
import { AdminDailyDeposits } from './admin-daily-deposits'
import { AdminUsers } from './admin-users'
import { AdminLocalAdmins } from './admin-local-admins'

const sections = [
  { label: 'Overview', icon: LayoutDashboard },
  { label: 'Deposit requests', icon: ArrowDownLeft },
  { label: 'Withdrawal requests', icon: ArrowUpRight },
  { label: 'Payment receivers', icon: Landmark },
  { label: 'User management', icon: UsersRound },
  { label: 'Local admins', icon: ShieldCheck },
  { label: 'Platform settings', icon: Settings },
] as const
type Section = typeof sections[number]['label']

export function AdminPanel() {
  const [section, setSection] = useState<Section>('Overview')
  const [collapsed, setCollapsed] = useState(false)
  const [status, setStatus] = useState('Pending')
  const [search, setSearch] = useState('')
  const [isAdmin, setIsAdmin] = useState<boolean | null>(null)
  const [accessError, setAccessError] = useState('')
  const [notificationError, setNotificationError] = useState('')
  const seenDepositProofs = useRef<Set<string> | null>(null)
  useEffect(() => {
    let active = true
    void (async () => {
      try {
        const { data, error: userError } = await supabase.auth.getUser()
        if (userError) throw userError
        if (!data.user) {
          if (active) setIsAdmin(false)
          return
        }
        const { data: ok, error: roleError } = await supabase.rpc('has_role', {
          _user_id: data.user.id,
          _role: 'admin',
        })
        if (roleError) throw roleError
        if (active) setIsAdmin(ok === true)
      } catch (cause) {
        if (!active) return
        setIsAdmin(false)
        setAccessError(cause instanceof Error ? cause.message : 'Could not verify admin access.')
      }
    })()
    return () => { active = false }
  }, [])
  useEffect(() => {
    if (isAdmin !== true) return
    let active = true
    let running = false

    async function checkForNewDeposits() {
      if (running || document.hidden) return
      running = true
      try {
        const { data, error } = await supabase
          .from('deposits')
          .select('id, amount, payment_method')
          .eq('status', 'pending')
          .neq('proof_path', '')
          .order('created_at', { ascending: false })
          .limit(200)
        if (error) throw error
        if (!active) return

        const deposits = data ?? []
        const knownIds = seenDepositProofs.current
        if (knownIds) {
          const newlySubmitted = deposits.filter(deposit => !knownIds.has(deposit.id))
          if (newlySubmitted.length) {
            const amount = newlySubmitted.reduce((sum, deposit) => sum + Number(deposit.amount), 0)
            toast.info(newlySubmitted.length === 1 ? 'New deposit proof received' : `${newlySubmitted.length} new deposit proofs received`, {
              description: `${newlySubmitted.map(deposit => deposit.payment_method.toUpperCase()).join(', ')} · ₹${amount.toLocaleString('en-IN')}`,
              action: {
                label: 'Review',
                onClick: () => {
                  setSection('Deposit requests')
                  setSearch('')
                  setStatus('Pending')
                },
              },
            })
          }
        }
        seenDepositProofs.current = new Set([
          ...(knownIds ?? []),
          ...deposits.map(deposit => deposit.id),
        ])
        setNotificationError('')
      } catch (cause) {
        console.error('Could not check for new deposit notifications.', cause)
        if (active) setNotificationError('New deposit alerts are temporarily unavailable.')
      } finally {
        running = false
      }
    }

    void checkForNewDeposits()
    const timer = window.setInterval(() => { void checkForNewDeposits() }, 15000)
    const onVisibilityChange = () => { if (!document.hidden) void checkForNewDeposits() }
    document.addEventListener('visibilitychange', onVisibilityChange)
    return () => {
      active = false
      window.clearInterval(timer)
      document.removeEventListener('visibilitychange', onVisibilityChange)
    }
  }, [isAdmin])
  function selectSection(next: Section) { setSection(next); setSearch(''); setStatus(next === 'User management' ? 'All users' : 'Pending') }
  const users = section === 'User management'
  const columns = users ? ['User ID', 'Mobile number', 'Available balance', 'Status', 'Actions'] : ['User ID', 'Mobile number', 'Amount', section === 'Deposit requests' ? 'UTR / Reference' : 'Payout account', 'Payment proof', 'Timestamp', 'Status', 'Actions']
  if (isAdmin !== true) {
    return <main className="flex min-h-screen items-center justify-center bg-background p-6">
      <section className="w-full max-w-md rounded-2xl border bg-card p-6 text-center shadow-sm">
        <ShieldCheck className="mx-auto mb-3 text-primary" size={30} />
        <h1 className="text-lg font-semibold">{isAdmin === null ? 'Checking admin access…' : 'Admin access required'}</h1>
        <p className="mt-2 text-sm text-muted-foreground">
          {isAdmin === null ? 'Please wait while we verify your account.' : accessError || 'This workspace is only available to authorized administrators.'}
        </p>
        {isAdmin === false && <Button asChild className="mt-5 w-full"><Link to="/">Back to TataPay</Link></Button>}
      </section>
    </main>
  }
  return <div className={`admin-frame ${collapsed ? 'admin-collapsed' : ''}`}>
    <aside className="admin-sidebar">
      <Link to="/" className="brand" aria-label="TataPay home"><img src={logo} alt="" width={36} height={36} className="brand-logo" /><span className="admin-nav-label">tatapay<span className="text-primary">.</span></span></Link>
      <div className="admin-nav-caption admin-nav-label">ADMIN WORKSPACE</div>
      <nav aria-label="Admin navigation">{sections.map(item => <Button key={item.label} variant={section === item.label ? 'secondary' : 'ghost'} className={`admin-nav-button ${section === item.label ? 'admin-nav-active' : ''}`} title={item.label} aria-label={item.label} aria-pressed={section === item.label} onClick={() => selectSection(item.label)}><item.icon size={19}/><span className="admin-nav-label">{item.label}</span></Button>)}</nav>
      <Link to="/my" className="admin-return"><ArrowLeft size={17}/><span className="admin-nav-label">Back to app</span></Link>
    </aside>
    <div className="admin-workspace">
      <header className="admin-header"><div className="flex items-center gap-3"><Button variant="ghost" size="icon" aria-label={collapsed ? 'Expand sidebar' : 'Collapse sidebar'} onClick={() => setCollapsed(!collapsed)}>{collapsed ? <PanelLeftOpen/> : <PanelLeftClose/>}</Button><span className="font-semibold text-sm">Admin control panel</span></div><span className="admin-preview"><ShieldCheck size={14}/>Preview</span></header>
      <main className="admin-main">
        {notificationError && <p className="mb-3 text-sm text-destructive" role="status">{notificationError}</p>}
        <div className="admin-page-heading"><div><p className="eyebrow">MINTPAY / ADMIN</p><h1 className="page-title">{section}</h1></div><span className="text-xs text-muted-foreground">INR · ₹</span></div>
        {section === 'Platform settings' ? <AdminSettings /> : section === 'Local admins' ? <AdminLocalAdmins /> : section === 'User management' ? <><AdminUsers /><AdminWalletCredits /></> : section === 'Overview' ? <>
          <AdminOverviewMetrics />
          <AdminDailyDeposits />
          <section className="admin-section"><div className="section-heading"><h2>Review queue</h2><span className="text-xs text-muted-foreground">Awaiting connection</span></div><div className="admin-queue">{[{title:'Deposit requests',text:'Payment verification',icon:ArrowDownLeft},{title:'Withdrawal requests',text:'Payout review',icon:ArrowUpRight}].map(item => <div key={item.title} className="admin-queue-row"><span className="icon-tile"><item.icon size={19}/></span><div className="flex-1"><strong>{item.title}</strong><p>{item.text}</p></div><Button variant="outline" onClick={() => selectSection(item.title as Section)}>Review<ArrowUpRight/></Button></div>)}</div></section>
        </> : <section className="admin-section">
          <div className="admin-controls"><div className="admin-search"><Search size={17}/><input aria-label={users ? 'Search users by ID or mobile' : 'Search requests'} placeholder={users ? 'Search user ID or mobile number' : section === 'Payment receivers' ? 'Search receiver name or UPI ID' : 'Search user ID, mobile or reference'} value={search} maxLength={100} onChange={e => setSearch(e.target.value)}/></div>                    {section !== 'Payment receivers' && <select aria-label="Filter status" value={status} onChange={e=>setStatus(e.target.value)}>{(users ? ['All users','Active','Blocked'] : section === 'Deposit requests' ? ['Pending','Completed','Rejected','Cancelled','Expired','All requests'] : ['Pending','Completed','Rejected','All requests']).map(s => <option key={s}>{s}</option>)}</select>}</div>
          {isAdmin && section === 'Payment receivers' ? <AdminPayins search={search}/> : isAdmin && section === 'Deposit requests' ? <AdminDeposits status={status} search={search}/> : isAdmin && section === 'Withdrawal requests' ? <AdminWithdrawals status={status} search={search}/> : <div className="admin-table-scroll"><table className="admin-table"><thead><tr>{columns.map(c=><th key={c}>{c}</th>)}</tr></thead><tbody><tr><td colSpan={columns.length}><div className="admin-empty"><Inbox size={35}/><h2>{search ? 'No matching records' : users ? 'No user records available' : section === 'Deposit requests' ? 'No deposit requests available' : section === 'Payment receivers' ? 'No payment receivers added yet' : 'No withdrawal requests available'}</h2><p>Connect accounts to view {users ? 'registered users' : section === 'Payment receivers' ? 'payment receivers' : 'payment requests'}.</p></div></td></tr></tbody></table></div>}
        </section>}
      </main>
    </div>
  </div>
}