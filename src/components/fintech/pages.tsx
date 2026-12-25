import { useEffect, useState } from 'react'
import { useWallet } from '@/hooks/use-wallet'
import { Link, useNavigate } from '@tanstack/react-router'
import { useQueryClient } from '@tanstack/react-query'
import { Copy, Check, ArrowDownLeft, ArrowUpRight, Wallet, Coins, UserRound, ShieldCheck, ChevronRight, CircleHelp, Settings, Upload, CalendarDays, LogOut } from 'lucide-react'
import { supabase } from '@/integrations/supabase/client'
import { Button } from '@/components/ui/button'
import { Dialog, DialogContent, DialogTitle, DialogDescription } from '@/components/ui/dialog'
import { PageHeading, EmptyState } from './shell'

export function PaymentPage() {
 const [method,setMethod]=useState('UPI'); const [copied,setCopied]=useState(false);const [error,setError]=useState('');const [notice,setNotice]=useState(false)
 return <><PageHeading title="Add money" subtitle="A simple, secure start to your next step."/><div className="form-layout"><section className="form-panel"><h2>Choose a payment method</h2><div className="method-tabs">{['UPI','Bank transfer','USDT'].map(m=><Button key={m} variant={method===m?'default':'secondary'} className="method-tab" onClick={()=>setMethod(m)}>{m}</Button>)}</div>{method==='UPI'?<><div className="upi-box"><span>PAYMENT UPI ID</span><div className="upi-copy">7389737321@ptaxis<Button variant="ghost" size="icon" aria-label="Copy UPI ID" onClick={async()=>{try{await navigator.clipboard.writeText('7389737321@ptaxis');setCopied(true);setTimeout(()=>setCopied(false),2500)}catch{setError('Could not copy. Please select the UPI ID manually.')}}}>{copied?<Check/>:<Copy/>}</Button></div></div><p className="notice">Deposits are credited only after payment verification. Keep your transaction reference number.</p></>:<p className="notice">{method==='USDT'?'A verified USDT network and wallet address have not been provided.':'Verified bank account details have not been provided.'} Please use UPI until these details are available.</p>}</section><section className="form-panel"><h2>Deposit details</h2><form onSubmit={e=>{e.preventDefault();const data=new FormData(e.currentTarget);const amount=Number(data.get('amount'));const utr=String(data.get('utr')??'').trim();if(!Number.isFinite(amount)||amount<=0||amount>10000000){setError('Enter a valid amount between ₹1 and ₹1,00,00,000.');return}if(!/^[a-zA-Z0-9-]{6,50}$/.test(utr)){setError('Enter a valid transaction reference (6–50 characters).');return}setError('');setNotice(true)}}><label className="field-label" htmlFor="amount">Amount paid</label><input className="form-input" id="amount" name="amount" type="number" min="1" max="10000000" step="0.01" placeholder="₹ 0.00" required/><label className="field-label" htmlFor="utr">UTR / Transaction reference</label><input className="form-input" id="utr" name="utr" maxLength={50} placeholder="Enter your payment reference" required/><label className="field-label flex items-center gap-2" htmlFor="proof"><Upload size={14}/> Payment proof <span className="text-muted-foreground font-normal">(optional)</span></label><input id="proof" type="file" accept="image/png,image/jpeg,image/webp" className="text-xs w-full text-muted-foreground" onChange={e=>{const file=e.target.files?.[0];if(file&&file.size>5*1024*1024){setError('Choose an image smaller than 5 MB.');e.target.value=''}else setError('')}}/>{error&&<p className="error-text" role="alert">{error}</p>}<Button type="submit" className="form-submit">Submit deposit<ArrowUpRight/></Button></form></section></div><section className="mt-7"><div className="section-heading"><h2>Deposit history</h2><Link to="/transactions" className="text-primary text-xs">View all</Link></div><div className="transaction-box"><EmptyState title="No deposit transactions yet"/></div></section><ConnectionDialog open={notice} setOpen={setNotice}/></>
}
function ConnectionDialog({open,setOpen}:{open:boolean;setOpen:(v:boolean)=>void}) {return <Dialog open={open} onOpenChange={setOpen}><DialogContent><DialogTitle>Account connection required</DialogTitle><DialogDescription>This is an interface preview. Registration, payment submissions, and approvals are not connected yet. No transaction has been submitted and no money has been credited.</DialogDescription><Button onClick={()=>setOpen(false)}>Got it</Button></DialogContent></Dialog>}
export { WithdrawPage } from './withdraw'
export function StatisticsPage(){const wallet=useWallet(); const fmt=(n:number)=>n.toLocaleString('en-IN',{minimumFractionDigits:2,maximumFractionDigits:2});return <><div className="stats-overview"><div><h1 className="page-title">Statistics</h1><p className="text-sm text-muted-foreground">A clearer picture of your money.</p></div><select aria-label="Statistics period"><option>This month</option><option>This week</option><option>All time</option></select></div><div className="stat-grid">{[{name:'Available balance',value:wallet.balance,icon:Wallet,tone:'blue'},{name:'Total deposits',value:wallet.totalDeposits,icon:ArrowDownLeft,tone:''},{name:'Total withdrawals',value:wallet.totalWithdrawals,icon:ArrowUpRight,tone:'yellow'},{name:'Commission',value:wallet.reward,icon:Coins,tone:''}].map(s=><section className="stat-tile" key={s.name}><span className={`icon-tile ${s.tone}`}><s.icon size={21}/></span><div className="summary-label">{s.name}</div><strong>₹ {wallet.loading ? '…' : fmt(s.value)}</strong></section>)}</div>{wallet.error && <p className="error-text" role="alert">{wallet.error}</p>}<section className="form-panel"><div className="section-heading"><h2 className="mb-0">Payment overview</h2><span className="text-xs text-muted-foreground flex items-center gap-1"><CalendarDays size={13}/> {wallet.deposits.length + wallet.withdrawals.length} transactions</span></div><div className="chart-empty"><p>Deposits: ₹ {fmt(wallet.totalDeposits)} · Withdrawals: ₹ {fmt(wallet.totalWithdrawals)}</p></div><div className="flex justify-between text-xs text-muted-foreground pt-4"><span>Deposits <span className="text-primary">●</span></span><span>Withdrawals <span className="text-sky">●</span></span></div></section><div className="grid grid-cols-2 gap-4 mt-5"><section className="stat-tile"><div className="summary-label">In-process amount</div><strong>₹ {fmt(wallet.reserved + wallet.pendingDeposits)}</strong></section><section className="stat-tile"><div className="summary-label">In-process orders</div><strong>{[...wallet.deposits,...wallet.withdrawals].filter(row=>row.status==='pending').length}</strong></section></div></>}
export function TransactionsPage() {
 const [tab, setTab] = useState('All')
 const { deposits, withdrawals, credits, loading, error } = useWallet()
 const transactions = [
  ...deposits.map(item => ({ id: item.id, amount: item.amount, status: item.status, created_at: item.created_at, bonus: item.bonus, kind: 'deposit' as const })),
  ...withdrawals.map(item => ({ id: item.id, amount: item.amount, status: item.status, created_at: item.created_at, bonus: null, kind: 'withdrawal' as const })),
  ...credits.map(item => ({ id: item.id, amount: item.amount, status: 'credited', created_at: item.created_at, bonus: null, kind: 'credit' as const })),
 ].filter(item => tab === 'All' || (tab === 'Deposits' ? item.kind === 'deposit' : item.kind === 'withdrawal'))
  .sort((left, right) => Date.parse(right.created_at) - Date.parse(left.created_at))
 const emptyTitle = tab === 'Deposits' ? 'No deposit transactions yet' : tab === 'Withdrawals' ? 'No withdrawal history yet' : 'No transactions yet'

 return <>
  <PageHeading title="Transactions" subtitle="Every step of your money’s journey."/>
  <div className="filter-tabs">{['All', 'Deposits', 'Withdrawals'].map(item => <Button key={item} variant={tab === item ? 'default' : 'secondary'} onClick={() => setTab(item)}>{item}</Button>)}</div>
  {error && <p className="error-text" role="alert">{error}</p>}
  <div className="transaction-box">
   {loading ? <p className="p-4 text-sm text-muted-foreground">Loading transactions…</p> : transactions.length === 0
    ? <EmptyState title={emptyTitle} subtitle="Completed and pending payments will appear here."/>
    : <div className="p-3 space-y-2">{transactions.map(item => <div key={`${item.kind}-${item.id}`} className="flex justify-between gap-3 border-b border-border pb-2 text-sm">
      <div>
       <strong>{item.kind === 'withdrawal' ? 'Withdrawal · ' : item.kind === 'credit' ? 'Wallet credit · ' : 'Deposit · '}₹ {Number(item.amount).toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}</strong>
       {item.kind === 'deposit' && item.status === 'approved' && <span className="text-primary"> +₹ {Number(item.bonus ?? 0).toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}</span>}
       <time className="block text-xs text-muted-foreground" dateTime={item.created_at}>{new Date(item.created_at).toLocaleString('en-IN')}</time>
      </div>
      <span className="shrink-0 text-xs font-semibold capitalize">{item.status}</span>
     </div>)}</div>}
  </div>
 </>
}
function AdminControlPanelOption() {
 const [isAdmin,setIsAdmin]=useState(false)
 useEffect(()=>{let active=true;void(async()=>{try{const{data:userData,error:userError}=await supabase.auth.getUser();if(userError)throw userError;if(!userData.user)return;const{data,error}=await supabase.rpc('has_role',{_user_id:userData.user.id,_role:'admin'});if(error)throw error;if(active)setIsAdmin(data===true)}catch(error){console.error('Could not verify admin role for account navigation.',error)}})();return()=>{active=false}},[])
 if(!isAdmin)return null
 return <Button variant="outline" asChild className="w-full mt-5"><Link to="/admin"><ShieldCheck size={17}/>Admin control panel<ChevronRight size={15}/></Link></Button>
}
function LocalAdminPanelOption() {
 const [isLocalAdmin,setIsLocalAdmin]=useState(false)
 useEffect(()=>{let active=true;void(async()=>{try{const{data:userData,error:userError}=await supabase.auth.getUser();if(userError)throw userError;if(!userData.user)return;const{data,error}=await supabase.rpc('local_admin_has_access');if(error)throw error;if(active)setIsLocalAdmin(data===true)}catch(error){console.error('Could not verify local admin access for account navigation.',error)}})();return()=>{active=false}},[])
 if(!isLocalAdmin)return null
 return <Button variant="outline" asChild className="w-full mt-3"><Link to="/local-admin"><ShieldCheck size={17}/>Local admin panel<ChevronRight size={15}/></Link></Button>
}
export function MyPage() {
 const navigate = useNavigate()
 const queryClient = useQueryClient()
 const [info, setInfo] = useState<string | null>(null)
 const [user, setUser] = useState<{ id: string; phone: string | undefined } | null | undefined>(undefined)
 const [uniqueId, setUniqueId] = useState<string | null>(null)
 const [copied, setCopied] = useState(false)

 useEffect(() => {
  supabase.auth.getUser().then(async ({ data }) => {
   if (!data.user) { setUser(null); return }
   setUser({ id: data.user.id, phone: data.user.phone ?? undefined })
   const { data: profile } = await supabase.from('profiles').select('unique_id').eq('id', data.user.id).maybeSingle()
   setUniqueId(profile?.unique_id ?? null)
  })
 }, [])

 async function signOut() {
  await queryClient.cancelQueries()
  queryClient.clear()
  await supabase.auth.signOut()
  navigate({ to: '/auth', replace: true })
 }

 return <>
  <PageHeading title="My account" subtitle="Your space. Your preferences." />
  {user === undefined
   ? <div className="account-profile"><div className="profile-avatar"><UserRound size={30} /></div><div><h2 className="font-bold text-xl">Loading…</h2></div></div>
   : user
    ? <>
      <div className="account-profile">
       <div className="profile-avatar"><UserRound size={30} /></div>
       <div>
        <h2 className="font-bold text-xl">{user.phone ? `+${user.phone}` : 'TataPay member'}</h2>
        <p className="text-muted-foreground text-xs mt-1 flex items-center gap-1">
         Your ID: <strong className="text-foreground">{uniqueId ?? '…'}</strong>
         {uniqueId && <Button variant="ghost" size="icon" className="h-6 w-6" aria-label="Copy your ID" onClick={async () => { await navigator.clipboard.writeText(uniqueId); setCopied(true); setTimeout(() => setCopied(false), 2000) }}>
          {copied ? <Check size={12} /> : <Copy size={12} />}
         </Button>}
        </p>
       </div>
      </div>
      <div className="form-panel">
       <div className="account-menu">
        {[
         { name: 'Account details', icon: UserRound, text: `Signed in with ${user.phone ? `+${user.phone}` : 'your mobile number'}. Your unique TataPay ID is ${uniqueId ?? 'being created'}.` },
         { name: 'Security', icon: ShieldCheck, text: 'Your account is protected by one-time SMS codes. No password to remember.' },
         { name: 'Preferences', icon: Settings, text: 'Currency: Indian rupee (INR). Language: English.' },
         { name: 'Help & support', icon: CircleHelp, text: 'Contact TataPay support or browse FAQs.' },
        ].map(item => <Button key={item.name} variant="ghost" onClick={() => item.name === 'Help & support' ? navigate({ to: '/support' }) : setInfo(item.text)}>
         <span className="flex gap-3 items-center"><item.icon size={17} />{item.name}</span><ChevronRight size={15} />
        </Button>)}
       </div>
       <AdminControlPanelOption />
       <LocalAdminPanelOption />
       <Button variant="outline" className="w-full mt-3" onClick={signOut}><LogOut size={17} />Sign out</Button>
      </div>
     </>
    : <div className="form-panel text-center">
      <div className="profile-avatar mx-auto mb-4"><UserRound size={30} /></div>
      <h2 className="font-bold text-xl mb-1">You’re not signed in</h2>
      <p className="text-muted-foreground text-xs mb-5">Sign in with your mobile number to get your own TataPay ID and manage your account.</p>
      <Button asChild className="form-submit"><Link to="/auth">Sign in / Create account<ArrowUpRight /></Link></Button>
     </div>}
  <Dialog open={info !== null} onOpenChange={value => { if (!value) setInfo(null) }}>
   <DialogContent><DialogTitle>My account</DialogTitle><DialogDescription>{info}</DialogDescription></DialogContent>
  </Dialog>
 </>
}
