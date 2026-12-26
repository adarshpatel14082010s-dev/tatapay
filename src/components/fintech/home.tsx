import { Link } from '@tanstack/react-router'
import { ArrowDownLeft, ArrowUpRight, Landmark, Smartphone, Coins, ListTodo, Gift, Copy, ShieldCheck, Wallet, ChevronRight } from 'lucide-react'
import { useEffect, useState } from 'react'
import { useWallet } from '@/hooks/use-wallet'
import { usePlatformSettings } from '@/hooks/use-platform-settings'
import { Button } from '@/components/ui/button'
import { Dialog, DialogContent, DialogTitle, DialogDescription } from '@/components/ui/dialog'
import { supabase } from '@/lib/db'
import { EmptyState, ArrowLink } from './shell'
import rewardsWallet from '@/assets/rewards-wallet.png'

const ANNOUNCEMENT_SESSION_KEY = 'tatapay.dismissed-announcement'

function getDismissedAnnouncement() {
 try {
  return typeof window === 'undefined' ? null : window.sessionStorage.getItem(ANNOUNCEMENT_SESSION_KEY)
 } catch (error) {
  console.error('Could not read announcement dismissal state.', error)
  return null
 }
}

function saveDismissedAnnouncement(announcementKey: string) {
 try {
  window.sessionStorage.setItem(ANNOUNCEMENT_SESSION_KEY, announcementKey)
 } catch (error) {
  console.error('Could not save announcement dismissal state.', error)
 }
}

export function HomePage() {
 const [detail, setDetail] = useState<string|null>(null)
 const [announcementOpen, setAnnouncementOpen] = useState(false)
 const [dismissedAnnouncement, setDismissedAnnouncement] = useState<string|null>(null)
 const [announcementPosterFailed, setAnnouncementPosterFailed] = useState(false)
 const { deposits: deps, withdrawals, credits, uniqueId: uid, balance, totalDeposits: total, totalWithdrawals, loading, error } = useWallet()
 const { settings } = usePlatformSettings()
 const announcementKey = `${settings?.announcement_title ?? ''}\u0000${settings?.announcement_body ?? ''}\u0000${settings?.announcement_image_path ?? ''}`
 const hasAnnouncement = Boolean(
  settings?.announcement_active &&
  (settings.announcement_title.trim() || settings.announcement_body.trim() || settings.announcement_image_path),
 )
 const announcementImageUrl = settings?.announcement_image_path
  ? supabase.storage.from('announcement-posters').getPublicUrl(settings.announcement_image_path).data.publicUrl
  : null
 useEffect(() => {
  setAnnouncementPosterFailed(false)
 }, [announcementImageUrl])
 useEffect(() => {
  if (!hasAnnouncement) {
   setAnnouncementOpen(false)
   setDismissedAnnouncement(null)
   return
  }
  if (getDismissedAnnouncement() === announcementKey) {
   setDismissedAnnouncement(announcementKey)
   setAnnouncementOpen(false)
   return
  }
  if (announcementKey !== dismissedAnnouncement) setAnnouncementOpen(true)
 }, [hasAnnouncement, announcementKey, dismissedAnnouncement])
 const fmt = (n:number)=>n.toLocaleString('en-IN',{minimumFractionDigits:2,maximumFractionDigits:2})
 const recent = [...deps.map(d=>({ id:d.id, amount:d.amount, status:d.status, created_at:d.created_at, bonus:d.bonus, kind:'deposit' as const })), ...withdrawals.map(w=>({ id:w.id, amount:w.amount, status:w.status, created_at:w.created_at, bonus:null, kind:'withdrawal' as const })), ...credits.map(c=>({ id:c.id, amount:c.amount, status:'credited', created_at:c.created_at, bonus:null, kind:'credit' as const }))].sort((a,b)=>Date.parse(b.created_at)-Date.parse(a.created_at)).slice(0,5)
 return <>
 {error && <p className="error-text" role="alert">{error}</p>}
 <div className="welcome-row"><div><div className="eyebrow">A fresh start. More possibilities.</div><h1>Hello, welcome <span className="text-primary">↗</span></h1></div><div className="user-id">ID: {uid}<Button variant="ghost" size="icon" aria-label="Copy user ID" onClick={()=>setDetail('Your user ID will be available after registration.')}><Copy size={13}/></Button></div></div>
 {hasAnnouncement && <button type="button" className="mb-4 flex w-full items-center gap-3 rounded-2xl border border-primary/20 bg-primary/5 p-3 text-left" onClick={() => { setAnnouncementPosterFailed(false); setAnnouncementOpen(true) }}><span className="flex-1"><span className="block text-xs font-semibold uppercase tracking-wide text-primary">Announcement</span><span className="mt-1 block font-semibold">{settings?.announcement_title || 'New update'}</span></span>{announcementImageUrl && <img src={announcementImageUrl} alt="" className="h-14 w-14 rounded-lg border object-cover" onError={(event) => { event.currentTarget.style.display = 'none' }} />}<ChevronRight size={18} className="text-primary" /></button>}
 <div className="balance-layout"><section className="balance-card"><div className="balance-label"><Wallet size={17}/> Available balance</div><div className="balance-number"><span>₹</span>{loading ? '…' : fmt(balance)}</div><div className="balance-bottom"><span className="flex items-center gap-1.5"><ShieldCheck size={13}/> A little today. More tomorrow.</span><Link to="/transactions" className="balance-detail">Details<ArrowUpRight size={14}/></Link></div></section><section className="summary-card"><div className="summary-line"><span className="icon-tile"><ArrowDownLeft size={22}/></span><div><div className="summary-label">Total deposits</div><div className="summary-value">₹ {loading ? '…' : fmt(total)}</div></div></div><div className="summary-line"><span className="icon-tile blue"><ArrowUpRight size={22}/></span><div><div className="summary-label">Total withdrawals</div><div className="summary-value">₹ {loading ? '…' : fmt(totalWithdrawals)}</div></div></div></section></div>
 <div className="quick-actions"><Link to="/usdt" className="quick-action"><Coins/><span>USDT<small>Digital payments</small></span></Link><Link to="/tasks" className="quick-action"><ListTodo/><span>Task<small>Your daily activities</small></span></Link><Link to="/refer" className="quick-action"><Gift/><span>Refer<small>₹50 first, then 1%</small></span></Link><Link to="/payment" className="quick-action"><ArrowDownLeft/><span>Deposit<small>Add money</small></span></Link><Link to="/withdraw" className="quick-action"><ArrowUpRight/><span>Withdraw<small>Cash out</small></span></Link></div>
 <section className="rewards-banner"><div><div className="reward-eyebrow">A LITTLE EXTRA, JUST FOR YOU</div><h2>New rewards await.</h2><p>Your next chapter starts with your first deposit.</p><Link to="/payment" className="rewards-link">Make a deposit<ArrowUpRight size={13}/></Link><Link to="/refer" className="rewards-link ml-4">Refer &amp; earn ₹50 first, then 1%<ArrowUpRight size={13}/></Link></div><img src={rewardsWallet} alt="TataPay wallet with a golden coin" width={816} height={816} loading="lazy"/></section>
 <div className="lower-layout"><section><div className="section-heading"><h2>Recent transactions</h2><ArrowLink to="/transactions">See all</ArrowLink></div><div className="transaction-box">{recent.length===0 ? <EmptyState title="No transactions yet" subtitle="Your deposits and withdrawals will appear here."/> : <div className="p-3 space-y-2">{recent.map(item=><div key={`${item.kind}-${item.id}`} className="flex justify-between text-sm border-b border-border pb-2"><div><strong>{item.kind==='credit' ? 'Wallet credit · ' : item.kind==='withdrawal' ? 'Withdrawal · ' : ''}₹ {fmt(item.amount)}</strong>{item.kind==='deposit' && item.status==='approved' && <span className="text-primary"> +₹ {fmt(item.bonus ?? 0)}</span>}<p className="text-xs text-muted-foreground">{new Date(item.created_at).toLocaleString('en-IN')}</p></div><span className="capitalize text-xs font-semibold">{item.status}</span></div>)}</div>}<div className="text-center pb-5"><Link to="/payment" className="text-primary text-xs font-semibold">Make your first deposit <span aria-hidden="true">→</span></Link></div></div></section><section><div className="section-heading"><h2>Deposit options</h2><span className="text-xs text-muted-foreground">Choose your way</span></div><div className="deposit-options">{[{name:'Bank transfer',icon:Landmark,tone:'blue'},{name:'UPI payment',icon:Smartphone,tone:''},{name:'USDT',icon:Coins,tone:'yellow'}].map(m=><Link to="/payment" key={m.name} className="deposit-option"><span className={`icon-tile ${m.tone}`}><m.icon size={18}/></span>{m.name}<ChevronRight/></Link>)}</div></section></div>
 <Dialog open={announcementOpen} onOpenChange={open=>{setAnnouncementOpen(open);if(!open){saveDismissedAnnouncement(announcementKey);setDismissedAnnouncement(announcementKey)}}}><DialogContent className="max-h-[90dvh] w-[calc(100vw-2rem)] max-w-lg overflow-y-auto rounded-2xl p-5"><DialogTitle className="pr-8 text-xl font-semibold">{settings?.announcement_title || 'Announcement'}</DialogTitle>{announcementImageUrl && !announcementPosterFailed && <img src={announcementImageUrl} alt={`${settings?.announcement_title || 'Announcement'} poster`} className="max-h-[55dvh] w-full rounded-lg border object-contain" onError={()=>setAnnouncementPosterFailed(true)} />}{announcementImageUrl && announcementPosterFailed && <p className="rounded-lg border border-destructive/30 bg-destructive/5 p-3 text-sm text-destructive" role="alert">The announcement poster could not be loaded. Check the published image settings.</p>}{settings?.announcement_body && <DialogDescription className="whitespace-pre-wrap text-foreground">{settings.announcement_body}</DialogDescription>}<Button className="w-full rounded-full" onClick={()=>setAnnouncementOpen(false)}>Next</Button></DialogContent></Dialog>
 <Dialog open={detail!==null} onOpenChange={open=>{if(!open)setDetail(null)}}><DialogContent><DialogTitle>My activity</DialogTitle><DialogDescription>{detail}</DialogDescription></DialogContent></Dialog>
 </>
}
