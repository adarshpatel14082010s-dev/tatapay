import { createFileRoute, Link } from '@tanstack/react-router'
import { useEffect, useState } from 'react'
import { ArrowLeft, Gift, Copy, Share2, UsersRound } from 'lucide-react'
import { toast } from 'sonner'
import { Button } from '@/components/ui/button'
import { AppShell } from '@/components/fintech/shell'
import { supabase } from '@/lib/db'
import { usePlatformSettings } from '@/hooks/use-platform-settings'
import { TransactionListSkeleton } from '@/components/fintech/data-skeletons'

type Referral = {
  referee_unique_id: string
  referee_name: string | null
  referred_at: string
  reward_amount: number
  reward_status: string
  rewarded_at: string | null
}

export const Route = createFileRoute('/refer')({
  head: () => ({
    meta: [
      { title: 'Refer & Earn — TataPay' },
      { name: 'description', content: 'Invite friends to TataPay and earn 1% of every approved deposit they make.' },
    ],
  }),
  component: ReferPage,
})

function ReferPage() {
  const { settings, loading: settingsLoading, error: settingsError } = usePlatformSettings()
  const [uniqueId, setUniqueId] = useState('')
  const [origin, setOrigin] = useState('')
  const [referrals, setReferrals] = useState<Referral[]>([])
  const [loading, setLoading] = useState(true)
  const [error, setError] = useState('')
  const [signedIn, setSignedIn] = useState(false)

  useEffect(() => {
    let active = true
    setOrigin(window.location.origin)
    void (async () => {
      try {
        const { data: auth, error: authError } = await supabase.auth.getUser()
        if (authError) throw authError
        if (!auth.user) {
          if (active) setSignedIn(false)
          return
        }
        if (active) setSignedIn(true)
        const [{ data: profile, error: profileError }, { data: referralData, error: referralError }] = await Promise.all([
          supabase.from('profiles').select('unique_id').eq('id', auth.user.id).maybeSingle(),
          supabase.rpc('get_my_referrals'),
        ])
        if (profileError) throw profileError
        if (referralError) throw referralError
        if (active) {
          setUniqueId(profile?.unique_id ?? '')
          setReferrals(referralData ?? [])
        }
      } catch (loadError) {
        console.error('Could not load referral information.', loadError)
        if (active) setError('Could not load your referral information. Please try again.')
      } finally {
        if (active) setLoading(false)
      }
    })()
    return () => { active = false }
  }, [])

  const referralLink = uniqueId && origin
    ? `${origin}/register?ref=${encodeURIComponent(uniqueId)}`
    : ''
  const referralAvailable = !settingsLoading && !settingsError && !!settings?.referral_active
  const totalEarned = referrals
    .filter((referral) => referral.reward_status === 'earned')
    .reduce((sum, referral) => sum + Number(referral.reward_amount), 0)

  async function copy(value: string, label: string) {
    try {
      await navigator.clipboard.writeText(value)
      toast.success(`${label} copied`)
    } catch (copyError) {
      console.error(`Could not copy ${label.toLowerCase()}.`, copyError)
      toast.error(`Could not copy ${label.toLowerCase()}. Please try again.`)
    }
  }

  return (
    <AppShell>
      <div className="mb-5 flex items-center gap-3">
        <Button variant="ghost" size="icon" asChild aria-label="Back">
          <Link to="/"><ArrowLeft size={20} /></Link>
        </Button>
        <div>
          <h1 className="page-title">Refer &amp; Earn</h1>
          <p className="text-sm text-muted-foreground">Invite friends and grow together.</p>
        </div>
      </div>

      <section className="form-panel mb-5 text-center">
        <div className="mx-auto mb-3 flex h-14 w-14 items-center justify-center rounded-full bg-primary/10 text-primary">
          <Gift size={28} />
        </div>
        <h2 className="text-xl font-bold">Invite friends &amp; earn ₹50, then 1%</h2>
        <p className="mt-2 text-sm text-muted-foreground">Get ₹50 total after your invited friend's first deposit is approved. After that, earn 1% of each later approved deposit. Rewards are added to your wallet after approval.</p>
        <p className="mt-2 text-sm font-semibold text-primary">Example: First ₹1,000 approved deposit = ₹50; each later ₹1,000 deposit = ₹10.</p>
        {settingsError && <p className="error-text mt-3" role="alert">{settingsError}</p>}
        {!settingsLoading && settings && !settings.referral_active && <p className="mt-3 text-sm text-muted-foreground">The referral campaign is not currently active.</p>}
      </section>

      {!signedIn && !loading && (
        <section className="form-panel mb-5 text-center">
          <p className="mb-4 text-sm text-muted-foreground">Sign in to get your referral code and track your rewards.</p>
          <Button asChild><Link to="/auth">Sign in</Link></Button>
        </section>
      )}

      {error && <p className="error-text mb-4" role="alert">{error}</p>}

      {signedIn && (
        <>
          <section className="form-panel mb-5">
            <label className="field-label" htmlFor="referral-code">Your TataPay referral code</label>
            <div className="flex gap-2">
              <input id="referral-code" className="form-input" value={loading ? 'Loading…' : uniqueId || 'Unavailable'} readOnly />
              <Button type="button" variant="outline" disabled={!uniqueId || !referralAvailable} onClick={() => void copy(uniqueId, 'Referral code')}>
                <Copy size={16} /> Copy code
              </Button>
            </div>
            <label className="field-label mt-5" htmlFor="referral-link">Your referral link</label>
            <div className="flex gap-2">
              <input id="referral-link" className="form-input min-w-0" value={loading ? 'Loading…' : referralLink} readOnly />
              <Button type="button" variant="outline" disabled={!referralLink || !referralAvailable} onClick={() => void copy(referralLink, 'Referral link')}>
                <Copy size={16} /> Copy link
              </Button>
            </div>
            <Button
              type="button"
              className="mt-4 w-full"
              disabled={!referralLink || !referralAvailable}
              onClick={() => {
                const message = `Join me on TataPay! Use my referral link: ${referralLink}`
                window.open(`https://api.whatsapp.com/send?text=${encodeURIComponent(message)}`, '_blank', 'noopener,noreferrer')
              }}
            >
              <Share2 size={17} /> Share on WhatsApp
            </Button>
          </section>

          <section className="form-panel">
            <div className="section-heading">
              <h2 className="flex items-center gap-2"><UsersRound size={18} /> Referral stats</h2>
            </div>
            <div className="grid grid-cols-2 gap-3">
              <div className="stat-tile"><div className="summary-label">Friends invited</div><strong>{loading ? '…' : referrals.length}</strong></div>
              <div className="stat-tile"><div className="summary-label">Total earned</div><strong>₹ {loading ? '…' : totalEarned.toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}</strong></div>
            </div>
            <h3 className="mb-3 mt-6 font-semibold">Your referrals</h3>
            {loading ? <TransactionListSkeleton rows={2} />
              : referrals.length === 0 ? <p className="text-sm text-muted-foreground">Your invited friends will appear here after they register.</p>
                : <ul className="divide-y divide-border">{referrals.map((referral) => (
                  <li key={referral.referee_unique_id} className="flex items-center justify-between gap-3 py-3">
                    <div className="min-w-0">
                      <p className="truncate text-sm font-medium">{referral.referee_name || 'TataPay member'}</p>
                      <p className="text-xs text-muted-foreground">{referral.referee_unique_id} · {new Date(referral.referred_at).toLocaleDateString('en-IN')}</p>
                    </div>
                    <span className={`shrink-0 text-sm font-medium ${referral.reward_status === 'earned' ? 'text-primary' : 'text-muted-foreground'}`}>
                      {referral.reward_status === 'earned' ? `₹${Number(referral.reward_amount).toFixed(2)} earned` : 'Pending'}
                    </span>
                  </li>
                ))}</ul>}
          </section>
        </>
      )}
    </AppShell>
  )
}
