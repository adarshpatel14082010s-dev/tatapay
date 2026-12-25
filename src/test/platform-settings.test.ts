import { describe, expect, it } from 'vitest'
import { defaultPlatformSettings, platformSettingsSchema } from '@/lib/platform-settings'

describe('platform settings first-deposit bonus tiers', () => {
  it('uses the TataPay INR deposit limits and cashback rate', () => {
    expect(defaultPlatformSettings.inr_min_deposit).toBe(300)
    expect(defaultPlatformSettings.inr_max_deposit).toBe(25000)
    expect(defaultPlatformSettings.inr_bonus_rate).toBe(0.06)
  })

  it('accepts multiple unique deposit thresholds', () => {
    const result = platformSettingsSchema.safeParse({
      ...defaultPlatformSettings,
      first_deposit_bonus_tiers: [
        { minimum: 500, bonus: 200 },
        { minimum: 1000, bonus: 500 },
      ],
      second_deposit_bonus_tiers: [
        { minimum: 1000, bonus: 500 },
        { minimum: 3000, bonus: 1500 },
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

  it('keeps the INR first and second deposit tiers separate from USDT bonus settings', () => {
    expect(defaultPlatformSettings.inr_bonus_rate).toBe(0.06)
    expect(defaultPlatformSettings.bonus_rate).toBe(0.042)
    expect(defaultPlatformSettings.first_deposit_bonus_tiers[0]).toEqual({ minimum: 1000, bonus: 300 })
    expect(defaultPlatformSettings.second_deposit_bonus_tiers[0]).toEqual({ minimum: 1000, bonus: 500 })
  })

  it('accepts public settings responses from databases without an announcement poster column', () => {
    const { announcement_image_path: _posterPath, ...settingsWithoutPoster } = defaultPlatformSettings
    const result = platformSettingsSchema.parse(settingsWithoutPoster)

    expect(result.announcement_image_path).toBeNull()
  })
})
