export type DailyDepositBonusTier = {
  threshold_amount: number;
  bonus_amount: number;
};

export const NEWBIE_DEPOSIT_THRESHOLD_CENTS = 5_000_000;
export const NEWBIE_DEPOSIT_BONUS_CENTS = 100_000;

export function approvedDepositTotalCents(
  deposits: Array<{ amount: number; status: string }>,
): number {
  return deposits.reduce(
    (total, deposit) =>
      deposit.status === "approved" ? total + Math.round(Number(deposit.amount) * 100) : total,
    0,
  );
}

export function isNewbieDepositBonusEligible(totalCents: number): boolean {
  return totalCents >= NEWBIE_DEPOSIT_THRESHOLD_CENTS;
}

export function getDailyDepositBonusTier(
  totalCents: number,
  tiers: DailyDepositBonusTier[],
): DailyDepositBonusTier | null {
  return (
    tiers
      .filter((tier) => totalCents >= Math.round(tier.threshold_amount * 100))
      .sort((left, right) => right.threshold_amount - left.threshold_amount)[0] ?? null
  );
}

export function indiaCalendarDay(value: Date | string): string {
  const parts = new Intl.DateTimeFormat("en-CA", {
    timeZone: "Asia/Kolkata",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }).formatToParts(new Date(value));
  const part = (type: "year" | "month" | "day") =>
    parts.find((item) => item.type === type)?.value ?? "";
  return `${part("year")}-${part("month")}-${part("day")}`;
}

export function previousCalendarDay(day: string): string {
  const date = new Date(`${day}T00:00:00.000Z`);
  date.setUTCDate(date.getUTCDate() - 1);
  return date.toISOString().slice(0, 10);
}
