import { describe, expect, it } from 'vitest'
import { defaultPlatformSettings, platformSettingsSchema } from '@/lib/platform-settings'

describe('platform settings first-deposit bonus tiers', () => {
  it('allows INR deposits starting at ₹100', () => {
    expect(defaultPlatformSettings.inr_min_deposit).toBe(100)
  })

  it('accepts multiple unique deposit thresholds', () => {
    const result = platformSettingsSchema.safeParse({
      ...defaultPlatformSettings,
      first_deposit_bonus_tiers: [
        { minimum: 500, bonus: 200 },
        { minimum: 1000, bonus: 500 },
      ],
    })

    expect(result.success).toBe(true)
  })

  it('rejects duplicate thresholds', () => {
    const result = platformSettingsSchema.safeParse({
      ...defaultPlatformSettings,
      first_deposit_bonus_tiers: [
        { minimum: 500, bonus: 200 },
        { minimum: 500, bonus: 500 },
      ],
    })

    expect(result.success).toBe(false)
  })
})
