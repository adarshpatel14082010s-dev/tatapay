import { useState } from 'react'
import { useServerFn } from '@tanstack/react-start'
import { Sparkles } from 'lucide-react'
import { Button } from '@/components/ui/button'
import { Dialog, DialogContent, DialogTitle, DialogDescription } from '@/components/ui/dialog'
import { getAuthHelp } from '@/lib/auth-help.functions'

export function AuthHelp() {
  const ask = useServerFn(getAuthHelp)
  const [open, setOpen] = useState(false)
  const [problem, setProblem] = useState('')
  const [steps, setSteps] = useState('')
  const [error, setError] = useState('')
  const [busy, setBusy] = useState(false)

  async function submit() {
    setError(''); setSteps('')
    if (problem.trim().length < 5) return setError('Please describe your problem in a few words.')
    setBusy(true)
    try {
      const res = await ask({ data: { problem: problem.trim() } })
      if (res.ok) setSteps(res.steps); else setError(res.error)
    } catch { setError('Could not prepare help right now. Please try again later.') }
    setBusy(false)
  }

  return (
    <>
      <button type="button" onClick={() => setOpen(true)} className="mx-auto mt-6 flex items-center gap-1.5 text-sm text-primary underline">
        <Sparkles size={16} /> Login / Sign up problem? Get help
      </button>
      <Dialog open={open} onOpenChange={setOpen}>
        <DialogContent className="max-h-[85dvh] overflow-y-auto">
          <DialogTitle>Get help with sign in</DialogTitle>
          <DialogDescription>Describe your problem in short. AI-powered help will suggest steps. Never share your password.</DialogDescription>
          <textarea className="min-h-24 w-full rounded-lg border border-border bg-card p-3 text-sm outline-none" maxLength={500} placeholder="e.g. Sign up karne par 'already registered' aa raha hai" value={problem} onChange={e => setProblem(e.target.value)} aria-label="Problem description" />
          <Button onClick={submit} disabled={busy} className="rounded-full">{busy ? 'Preparing steps…' : 'Get steps'}</Button>
          {error && <p className="error-text" role="alert">{error}</p>}
          {steps && <div className="whitespace-pre-wrap rounded-lg bg-muted p-3 text-sm text-foreground">{steps}</div>}
        </DialogContent>
      </Dialog>
    </>
  )
}
