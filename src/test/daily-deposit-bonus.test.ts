import { describe, expect, it } from "vitest";
import {
  approvedDepositTotalCents,
  getDailyDepositBonusTier,
  indiaCalendarDay,
  isNewbieDepositBonusEligible,
  NEWBIE_DEPOSIT_THRESHOLD_CENTS,
  previousCalendarDay,
} from "@/lib/daily-deposit-bonus";

const tiers = [
  { threshold_amount: 5000, bonus_amount: 35 },
  { threshold_amount: 10000, bonus_amount: 55 },
  { threshold_amount: 30000, bonus_amount: 138 },
  { threshold_amount: 50000, bonus_amount: 200 },
  { threshold_amount: 100000, bonus_amount: 368 },
];

describe("daily deposit bonus rules", () => {
  it("selects one highest tier at exact thresholds and between tiers", () => {
    expect(getDailyDepositBonusTier(499_999, tiers)).toBeNull();
    expect(
      [500_000, 1_000_000, 3_000_000, 5_000_000, 10_000_000].map(
        (total) => getDailyDepositBonusTier(total, tiers)?.bonus_amount,
      ),
    ).toEqual([35, 55, 138, 200, 368]);
    expect(getDailyDepositBonusTier(12_000_000, tiers)?.bonus_amount).toBe(368);
  });

  it("groups approval timestamps by the India calendar day", () => {
    expect(indiaCalendarDay("2026-12-03T19:00:00.000Z")).toBe("2026-12-04");
    expect(previousCalendarDay("2026-01-01")).toBe("2025-12-31");
  });

  it("counts only approved lifetime deposits toward the one-time Newbie threshold", () => {
    const total = approvedDepositTotalCents([
      { amount: 25_000, status: "approved" },
      { amount: 25_000, status: "pending" },
      { amount: 25_000, status: "approved" },
    ]);

    expect(total).toBe(5_000_000);
    expect(isNewbieDepositBonusEligible(NEWBIE_DEPOSIT_THRESHOLD_CENTS - 1)).toBe(false);
    expect(isNewbieDepositBonusEligible(total)).toBe(true);
  });
});
