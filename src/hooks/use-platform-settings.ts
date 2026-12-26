import { useCallback, useEffect, useState } from 'react'
import { platformSettingsSchema, type PlatformSettings } from '@/lib/platform-settings'
import { getPublicAppSettings } from '@/lib/public-settings.functions'

export function usePlatformSettings() {
  const [settings, setSettings] = useState<PlatformSettings | null>(null)
  const [loading, setLoading] = useState(true)
  const [error, setError] = useState('')
  const [revision, setRevision] = useState(0)
  const refresh = useCallback(() => setRevision(value => value + 1), [])

  useEffect(() => {
    let active = true
    async function load() {
      try {
        const data = await getPublicAppSettings()
        const parsed = platformSettingsSchema.safeParse(data)
        if (!parsed.success) throw new Error('The server returned invalid platform settings.')
        if (active) {
          setSettings(parsed.data)
          setError('')
        }
      } catch (cause) {
        console.error('Could not load platform settings.', cause)
        if (active) setError('Could not load current app settings. Please try again.')
      } finally {
        if (active) setLoading(false)
      }
    }

    void load()
    const timer = window.setInterval(() => { if (!document.hidden) void load() }, 10000)
    const onFocus = () => { void load() }
    window.addEventListener('focus', onFocus)
    return () => {
      active = false
      window.clearInterval(timer)
      window.removeEventListener('focus', onFocus)
    }
  }, [revision])

  return { settings, loading, error, refresh }
}
