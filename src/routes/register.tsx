import { createFileRoute, useNavigate, Link } from '@tanstack/react-router'
import { useEffect, useState } from 'react'
import { CircleUser, Lock, Phone, Link as LinkIcon, ArrowLeft } from 'lucide-react'
import { Button } from '@/components/ui/button'
import { supabase } from '@/integrations/supabase/client'
import { AuthHelp } from '@/components/auth-help'
import { registerWithPassword } from '@/lib/phone-auth.functions'

export const Route = createFileRoute('/register')({
  validateSearch: (search: Record<string, unknown>) => ({
    ref: typeof search['ref'] === 'string' ? search['ref'] : undefined,
    invite: typeof search['invite'] === 'string' ? search['invite'] : undefined,
  }),
  head: () => ({
    meta: [
      { title: 'Register — TataPay' },
      { name: 'description', content: 'Create your TataPay account with your mobile number and password.' },
      { property: 'og:title', content: 'Register — TataPay' },
      { property: 'og:description', content: 'Create your TataPay account with your mobile number and password.' },
      { property: 'og:type', content: 'website' },
      { name: 'twitter:card', content: 'summary' },
    ],
  }),
  component: RegisterPage,
})

function RegisterPage() {
  const navigate = useNavigate()
  const { ref, invite: inviteParam } = Route.useSearch()
  const [name, setName] = useState('')
  const [password, setPassword] = useState('')
  const [phone, setPhone] = useState('')
  const [invite, setInvite] = useState(() => (ref ?? inviteParam ?? '').trim())
  const [error, setError] = useState('')
  const [busy, setBusy] = useState(false)

  useEffect(() => {
    const referralCode = (ref ?? inviteParam ?? '').trim()
    if (referralCode) setInvite(referralCode)
  }, [ref, inviteParam])

  async function signUp(e: React.FormEvent) {
    e.preventDefault()
    setError('')
    if (name.trim().length < 2) return setError('Enter your name (at least 2 characters).')
    if (password.length < 6) return setError('Password must be at least 6 characters.')
    if (!/^[6-9]\d{9}$/.test(phone)) return setError('Enter a valid 10-digit mobile number.')
    setBusy(true)
    try {
      const res = await registerWithPassword({ data: { phone, password, name: name.trim(), inviteCode: invite.trim() || undefined } })
      if (!res.ok) { setBusy(false); return setError(res.error) }
      const { error: signInError } = await supabase.auth.signInWithPassword({ email: res.email, password })
      setBusy(false)
      if (signInError) return setError('Account created. Please sign in.')
      navigate({ to: '/' })
    } catch (err) {
      console.error(err)
      setBusy(false)
      setError('Could not create account. Please try again.')
    }
  }

  return (
    <div className="auth-screen">
      <header className="auth-header">
        <Link to="/auth" className="auth-back" aria-label="Back to sign in"><ArrowLeft size={22} /></Link>
        <h1>Register</h1>
      </header>
      <main className="auth-body">
        <form onSubmit={signUp} noValidate>
          <div className="auth-field">
            <CircleUser size={21} />
            <input className="auth-input" aria-label="User name" placeholder="User Name" maxLength={60} value={name} onChange={e => setName(e.target.value)} />
          </div>
          <div className="auth-field">
            <Lock size={21} />
            <input className="auth-input" aria-label="Password" type="password" placeholder="Password" maxLength={72} value={password} onChange={e => setPassword(e.target.value)} />
          </div>
          <div className="auth-field">
            <Phone size={21} />
            <span className="auth-prefix">+91</span>
            <span className="auth-divider" aria-hidden="true" />
            <input className="auth-input" aria-label="Phone" inputMode="numeric" placeholder="Phone" maxLength={10} value={phone} onChange={e => setPhone(e.target.value.replace(/\D/g, ''))} />
          </div>
          <div className="auth-field">
            <LinkIcon size={21} />
            <input className="auth-input" aria-label="Invite Code" placeholder="Invite Code" maxLength={40} value={invite} onChange={e => setInvite(e.target.value)} />
          </div>

          {error && <p className="error-text" role="alert">{error}</p>}

          <Button type="submit" className="auth-submit" disabled={busy}>{busy ? 'Please wait…' : 'Sign Up'}</Button>
        </form>
        <AuthHelp />
      </main>
    </div>
  )
}
