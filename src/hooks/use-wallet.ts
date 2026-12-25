import { useEffect, useState } from 'react'
import { supabase } from '@/integrations/supabase/client'
import type { Tables } from '@/integrations/supabase/types'
import { calculateWallet } from '@/lib/wallet'

type WalletData = { userId: string | null; uniqueId: string; signupBonus: number; referralBonus: number; deposits: Tables<'deposits'>[]; withdrawals: Tables<'withdrawals'>[]; credits: Tables<'wallet_credits'>[] }
const empty: WalletData = { userId: null, uniqueId: '—', signupBonus: 0, referralBonus: 0, deposits: [], withdrawals: [], credits: [] }

export function useWallet() {
  const [data, setData] = useState<WalletData>(empty)
  const [error, setError] = useState('')
  const [loading, setLoading] = useState(true)
  const [revision, setRevision] = useState(0)
  useEffect(() => {
    let active = true
    let running = false
    async function load() {
      if (running) return
      running = true
      try {
        const auth = await supabase.auth.getUser()
        if (!auth.data.user) {
          if (active) { setData(empty); setError(auth.error ? 'Could not verify your account. Please sign in again.' : ''); setLoading(false) }
          return
        }
        const userId = auth.data.user.id
        // Paginate so totals never stop at the Data API's row limit.
        async function deposits() {
          const result: Tables<'deposits'>[] = []
          for (let offset = 0; ; offset += 500) {
            const page = await supabase.from('deposits').select('*').eq('user_id', userId).order('created_at', { ascending: false }).order('id').range(offset, offset + 499)
            if (page.error) throw page.error
            result.push(...page.data)
            if (page.data.length < 500) return result
          }
        }
        async function withdrawals() {
          const result: Tables<'withdrawals'>[] = []
          for (let offset = 0; ; offset += 500) {
            const page = await supabase.from('withdrawals').select('*').eq('user_id', userId).order('created_at', { ascending: false }).order('id').range(offset, offset + 499)
            if (page.error) throw page.error
            result.push(...page.data)
            if (page.data.length < 500) return result
          }
        }
        async function credits() {
          const result: Tables<'wallet_credits'>[] = []
          for (let offset = 0; ; offset += 500) {
            const page = await supabase.from('wallet_credits').select('*').eq('user_id', userId).order('created_at', { ascending: false }).order('id').range(offset, offset + 499)
            if (page.error) throw page.error
            result.push(...page.data)
            if (page.data.length < 500) return result
          }
        }
        async function referralBonus() {
          let totalCents = 0
          for (let offset = 0; ; offset += 500) {
            const page = await supabase.from('referrals').select('reward_amount').eq('referrer_id', userId).eq('status', 'earned').range(offset, offset + 499)
            if (page.error) throw page.error
            totalCents += page.data.reduce((sum, referral) => sum + Math.round(Number(referral.reward_amount) * 100), 0)
            if (page.data.length < 500) return totalCents / 100
          }
        }
        const [d, w, c, profile, referralTotal] = await Promise.all([deposits(), withdrawals(), credits(), supabase.from('profiles').select('unique_id, signup_bonus').eq('id', userId).maybeSingle(), referralBonus()])
        if (profile.error) throw profile.error
        if (active) { setData({ userId, uniqueId: profile.data?.unique_id ?? '—', signupBonus: Number(profile.data?.signup_bonus ?? 0), referralBonus: referralTotal, deposits: d, withdrawals: w, credits: c }); setError('') }
      } catch {
        if (active) setError('Could not refresh your balance. Please try again before withdrawing.')
      } finally {
        running = false
        if (active) setLoading(false)
      }
    }
    void load()
    const timer = window.setInterval(() => { if (!document.hidden) void load() }, 10000)
    const focus = () => { void load() }
    window.addEventListener('focus', focus)
    document.addEventListener('visibilitychange', focus)
    return () => { active = false; window.clearInterval(timer); window.removeEventListener('focus', focus); document.removeEventListener('visibilitychange', focus) }
  }, [revision])
  return { ...data, ...calculateWallet(data.deposits, data.withdrawals, data.signupBonus, data.referralBonus, data.credits), error, loading, refresh: () => setRevision(value => value + 1) }
}