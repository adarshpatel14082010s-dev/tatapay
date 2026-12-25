import { z } from 'zod'

const faqSchema = z.object({
  question: z.string().max(200),
  answer: z.string().max(1000),
})

const firstDepositBonusTierSchema = z.object({
  minimum: z.number().int().min(0).max(10_000_000),
  bonus: z.number().min(0).max(10_000_000),
})

export const platformSettingsSchema = z.object({
  inr_min_deposit: z.number(),
  inr_max_deposit: z.number(),
  inr_bonus_rate: z.number().min(0).max(0.9999),
  inr_deposits_enabled: z.boolean(),
  usdt_min_deposit: z.number(),
  usdt_max_deposit: z.number(),
  inr_per_usdt: z.number(),
  bonus_rate: z.number(),
  usdt_deposits_enabled: z.boolean(),
  usdt_trc20_address: z.string(),
  usdt_bsc20_address: z.string(),
  min_withdrawal: z.number(),
  withdrawals_enabled: z.boolean(),
  withdrawal_methods: z.array(z.string()),
  first_deposit_bonus_tiers: z.array(firstDepositBonusTierSchema).min(1).max(20)
    .refine(tiers => new Set(tiers.map(tier => tier.minimum)).size === tiers.length, 'Thresholds must be unique.'),
  second_deposit_bonus_tiers: z.array(firstDepositBonusTierSchema).min(1).max(20)
    .refine(tiers => new Set(tiers.map(tier => tier.minimum)).size === tiers.length, 'Thresholds must be unique.'),
  referral_reward: z.number(),
  referral_enabled: z.boolean(),
  referral_active: z.boolean(),
  referral_starts_at: z.string().nullable().optional(),
  referral_ends_at: z.string().nullable().optional(),
  announcement_active: z.boolean(),
  announcement_title: z.string(),
  announcement_body: z.string(),
  announcement_image_path: z.string().nullable().default(null),
  support_contact: z.string(),
  faqs: z.array(faqSchema),
  updated_at: z.string().optional(),
})

export type PlatformSettings = z.infer<typeof platformSettingsSchema>

export const defaultPlatformSettings: PlatformSettings = {
  inr_min_deposit: 300,
  inr_max_deposit: 25000,
  inr_bonus_rate: 0.06,
  inr_deposits_enabled: true,
  usdt_min_deposit: 100,
  usdt_max_deposit: 100000,
  inr_per_usdt: 115,
  bonus_rate: 0.042,
  usdt_deposits_enabled: true,
  usdt_trc20_address: 'TVmmpq1cncD64RAXtJT5pyj12LhWBVQaV9',
  usdt_bsc20_address: '0xEace8ad4fdec0957803F117f0Ccfc0414C1d4131',
  min_withdrawal: 100,
  withdrawals_enabled: true,
  withdrawal_methods: ['Mobikwik', 'MoneyView', 'Paytm', 'Freecharge', 'Navi'],
  first_deposit_bonus_tiers: [
    { minimum: 1000, bonus: 300 },
    { minimum: 3000, bonus: 1000 },
    { minimum: 5000, bonus: 2000 },
    { minimum: 8000, bonus: 3000 },
    { minimum: 10000, bonus: 5000 },
    { minimum: 12000, bonus: 5500 },
    { minimum: 15000, bonus: 8000 },
    { minimum: 25000, bonus: 10000 },
  ],
  second_deposit_bonus_tiers: [
    { minimum: 1000, bonus: 500 },
    { minimum: 3000, bonus: 1500 },
    { minimum: 5000, bonus: 2500 },
    { minimum: 8000, bonus: 4000 },
    { minimum: 10000, bonus: 5000 },
    { minimum: 12000, bonus: 6000 },
    { minimum: 15000, bonus: 7500 },
    { minimum: 25000, bonus: 12500 },
  ],
  referral_reward: 0,
  referral_enabled: true,
  referral_active: true,
  referral_starts_at: null,
  referral_ends_at: null,
  announcement_active: false,
  announcement_title: '',
  announcement_body: '',
  announcement_image_path: null,
  support_contact: '',
  faqs: [],
}
