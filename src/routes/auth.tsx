import { createFileRoute, useNavigate, Link } from '@tanstack/react-router'
import { useEffect, useState } from 'react'
import { UserRound, Lock, CheckCircle2, Circle } from 'lucide-react'
import { Button } from '@/components/ui/button'
import { Dialog, DialogContent, DialogTitle, DialogDescription } from '@/components/ui/dialog'
import { supabase } from '@/lib/db'
import { AuthHelp } from '@/components/auth-help'
import logo from '@/assets/tatapay-logo.svg'

export const Route = createFileRoute('/auth')({
  head: () => ({
    meta: [
      { title: 'Sign in — TataPay' },
      { name: 'description', content: 'Sign in or register on TataPay with your mobile number.' },
      { property: 'og:title', content: 'Sign in — TataPay' },
      { property: 'og:description', content: 'Sign in or register on TataPay with your mobile number.' },
      { property: 'og:type', content: 'website' },
      { name: 'twitter:card', content: 'summary' },
    ],
  }),
  component: AuthPage,
})

const emailFor = (p: string) => `91${p}@phone.tatapay.app`


function AuthPage() {
  const navigate = useNavigate()
  const [phone, setPhone] = useState('')
  const [password, setPassword] = useState('')
  const [agree, setAgree] = useState(true)
  const [remember, setRemember] = useState(true)
  const [error, setError] = useState('')
  const [busy, setBusy] = useState(false)
  const [privacy, setPrivacy] = useState(false)
  const [checkingSession, setCheckingSession] = useState(true)

  const validPhone = /^[6-9]\d{9}$/.test(phone)

  useEffect(() => {
    let active = true
    void supabase.auth.getSession().then(({ data, error }) => {
      if (error) {
        console.error('Could not restore the existing sign-in session.', error)
        if (active) setCheckingSession(false)
        return
      }
      if (active && data.session) {
        navigate({ to: '/' })
      } else if (active) {
        setCheckingSession(false)
      }
    }).catch((error: unknown) => {
      console.error('Could not restore the existing sign-in session.', error)
      if (active) setCheckingSession(false)
    })
    return () => { active = false }
  }, [navigate])

  if (checkingSession) {
    return (
      <div className="flex min-h-dvh items-center justify-center bg-background">
        <img src={logo} alt="TataPay" width={96} height={96} className="h-24 w-24 object-contain" />
      </div>
    )
  }

  async function login(e: React.FormEvent) {
    e.preventDefault(); setError('')
    if (!validPhone) return setError('Enter a valid 10-digit mobile number.')
    if (!password) return setError('Enter your password.')
    if (!agree) return setError('Please agree to the User Privacy Agreement.')
    setBusy(true)
    const { error } = await supabase.auth.signInWithPassword({ email: emailFor(phone), password })
    setBusy(false)
    if (error) return setError('Wrong phone number or password.')
    navigate({ to: '/' })
  }

  const pill = 'flex items-center gap-3 rounded-full border border-border bg-card px-5 h-14 mb-4'
  return (
    <div className="min-h-dvh bg-background flex flex-col">
      <main className="mx-auto w-full max-w-sm px-6 pt-12 flex-1">
        <img src={logo} alt="TataPay logo" width={160} height={160} className="mx-auto mb-10 h-40 w-40 object-contain" />
        <form onSubmit={login}>
          <label className={pill}><UserRound className="text-foreground shrink-0" size={26} />
            <span className="text-muted-foreground">+91</span>
            <input className="flex-1 bg-transparent outline-none text-lg" placeholder="Phone" inputMode="numeric" maxLength={10} value={phone} onChange={e => setPhone(e.target.value.replace(/\D/g, ''))} aria-label="Phone" />
          </label>
          <label className={pill}><Lock className="text-foreground shrink-0" size={26} />
            <input className="flex-1 bg-transparent outline-none text-lg" type="password" placeholder="Password" maxLength={72} value={password} onChange={e => setPassword(e.target.value)} aria-label="Password" />
          </label>

          <div className="flex justify-between items-center text-sm mb-8">
            <Link to="/register" search={{ ref: undefined, invite: undefined }} className="text-primary underline">Register</Link>
            <button type="button" className="flex items-center gap-1.5 text-primary" onClick={() => setRemember(!remember)}>{remember ? <CheckCircle2 size={18} className="fill-primary text-primary-foreground" /> : <Circle size={18} />}Remember Me</button>
          </div>
          <div className="flex justify-center items-center gap-1.5 text-sm text-primary mb-3">
            <button type="button" onClick={() => setAgree(!agree)} aria-label="Agree to privacy agreement">{agree ? <CheckCircle2 size={18} className="fill-primary text-primary-foreground" /> : <Circle size={18} />}</button>
            Agree<button type="button" className="underline" onClick={() => setPrivacy(true)}>"User Privacy Agreement"</button>
          </div>
          {error && <p className="error-text text-center mb-2" role="alert">{error}</p>}
          <Button type="submit" disabled={busy} className="w-full h-14 rounded-full text-lg font-bold">
            {busy ? 'Please wait…' : 'Sign In'}
          </Button>
        </form>
        <div className="text-center mt-10">
          <button
            type="button"
            className="text-primary underline text-sm"
            onClick={() => setError('Password reset is unavailable without an OTP service. Please contact support.')}
          >
            Forget Password
          </button>
          <AuthHelp />
        </div>
      </main>
      <p className="text-right text-xs text-muted-foreground p-4">v5.0.5</p>
      <Dialog open={privacy} onOpenChange={setPrivacy}>
        <DialogContent><DialogTitle>User Privacy Agreement</DialogTitle>
          <DialogDescription>We use your mobile number only to verify your identity and secure your TataPay account. Your number is not shared with third parties except the SMS verification provider.</DialogDescription>
        </DialogContent>
      </Dialog>
    </div>
  )
}
