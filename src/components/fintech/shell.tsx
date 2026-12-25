import { Link } from '@tanstack/react-router'
import { Bell, Wallet, Home, CreditCard, ChartNoAxesColumnIncreasing, UserRound, ShieldCheck, Headphones, ArrowUpRight } from 'lucide-react'
import { useState } from 'react'
import { Button } from '@/components/ui/button'
import { Dialog, DialogContent, DialogTitle, DialogDescription } from '@/components/ui/dialog'
import type { ReactNode } from 'react'
import logo from '@/assets/tatapay-logo.svg'

export function AppShell({ children }: { children: ReactNode }) {
 const [notificationsOpen, setNotificationsOpen] = useState(false)
 return <div className="app-frame">
  <header className="topbar"><Link to="/" className="brand" aria-label="TataPay home"><img src={logo} alt="" width={36} height={36} className="brand-logo" />tatapay<span className="text-primary">.</span></Link><div className="header-tools"><span className="secure-label"><ShieldCheck size={14}/> Your money, in safe hands</span><Button variant="ghost" size="icon" aria-label="Notifications" onClick={()=>setNotificationsOpen(true)}><Bell size={21}/></Button><Link to="/my" className="profile-avatar" aria-label="My account"><UserRound size={19}/></Link></div></header>
  <main className="page-content">{children}</main>
  <Button asChild className="support-button" size="icon"><Link to="/support" aria-label="Contact support"><Headphones size={20}/></Link></Button>
  <nav className="bottom-nav" aria-label="Main navigation"><Link to="/" activeOptions={{exact:true}} className="nav-item"><Home/>Home</Link><Link to="/payment" className="nav-item"><CreditCard/>Payment</Link><div><Link to="/withdraw" className="wallet-nav" aria-label="Withdraw from wallet"><Wallet/></Link><div className="nav-wallet-label">Wallet</div></div><Link to="/statistics" className="nav-item"><ChartNoAxesColumnIncreasing/>Statistics</Link><Link to="/my" className="nav-item"><UserRound/>My</Link></nav>
  <Dialog open={notificationsOpen} onOpenChange={setNotificationsOpen}><DialogContent><DialogTitle>Notifications</DialogTitle><DialogDescription>You’re all caught up. No new notifications.</DialogDescription></DialogContent></Dialog>
 </div>
}
export function EmptyState({ title, subtitle }: { title: string; subtitle?: string }) {return <div className="empty-state"><CreditCard/><strong>{title}</strong>{subtitle && <p>{subtitle}</p>}</div>}
export function PageHeading({ title, subtitle }: {title:string;subtitle:string}) {return <div className="page-title-row"><h1 className="page-title">{title}</h1><p className="page-subtitle">{subtitle}</p></div>}
export function ArrowLink({to,children}:{to:'/'|'/payment'|'/transactions'|'/withdraw';children:ReactNode}) {return <Link to={to}>{children}<ArrowUpRight size={14}/></Link>}
