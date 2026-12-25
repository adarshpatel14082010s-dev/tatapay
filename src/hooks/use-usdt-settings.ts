import { useCallback, useEffect, useState } from 'react'
import { supabase } from '@/integrations/supabase/client'
import {
  createDefaultUsdtRate,
  loadUsdtRateWithFallback,
  readUsdtRateCache,
  type CachedUsdtRate,
  type UsdtRateSource,
} from '@/lib/usdt-rate'

function browserStorage(): Storage | null {
  try {
    return typeof window === 'undefined' ? null : window.localStorage
  } catch {
    return null
  }
}

type RateState = {
  rate: CachedUsdtRate
  source: UsdtRateSource
}

function initialRateState(): RateState {
  const cached = readUsdtRateCache(browserStorage())
  return {
    rate: cached ?? createDefaultUsdtRate(),
    source: cached ? 'cache' : 'default',
  }
}

export function useUsdtSettings() {
  const [rateState, setRateState] = useState(initialRateState)
  const [loading, setLoading] = useState(true)
  const [retryCount, setRetryCount] = useState(0)
  const retry = useCallback(() => {
    setLoading(true)
    setRetryCount(count => count + 1)
  }, [])

  useEffect(() => {
    let active = true
    async function load() {
      try {
        const result = await loadUsdtRateWithFallback(async signal => {
          const { data, error } = await supabase.rpc('get_usdt_deposit_settings').abortSignal(signal)
          if (error) throw error
          return data
        }, browserStorage())
        if (active) setRateState({ rate: result.rate, source: result.source })
      } catch {
        if (active) setRateState({ rate: createDefaultUsdtRate(), source: 'default' })
      } finally {
        if (active) setLoading(false)
      }
    }

    void load()
    const timer = window.setInterval(() => {
      if (!document.hidden) retry()
    }, 30000)
    const refreshOnFocus = () => retry()
    const refreshOnVisibility = () => {
      if (!document.hidden) retry()
    }
    window.addEventListener('focus', refreshOnFocus)
    document.addEventListener('visibilitychange', refreshOnVisibility)
    return () => {
      active = false
      window.clearInterval(timer)
      window.removeEventListener('focus', refreshOnFocus)
      document.removeEventListener('visibilitychange', refreshOnVisibility)
    }
  }, [retry, retryCount])

  return { ...rateState, loading, retry }
}
