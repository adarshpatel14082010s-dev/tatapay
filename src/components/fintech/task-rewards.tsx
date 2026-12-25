import { Link } from "@tanstack/react-router";
import { useEffect, useMemo, useState } from "react";
import type { ReactNode } from "react";
import { ArrowLeft, ChevronDown, CircleHelp, Gift, Star, UsersRound } from "lucide-react";
import { Button } from "@/components/ui/button";
import { supabase } from "@/integrations/supabase/client";
import type { Tables } from "@/integrations/supabase/types";
import {
  approvedDepositTotalCents,
  getDailyDepositBonusTier,
  indiaCalendarDay,
  isNewbieDepositBonusEligible,
  NEWBIE_DEPOSIT_BONUS_CENTS,
  previousCalendarDay,
} from "@/lib/daily-deposit-bonus";
import { formatInrCents } from "@/lib/usdt";
import { useWallet } from "@/hooks/use-wallet";

type TaskCategory = "newbie" | "team" | "daily";
type DailyBonusClaim = Pick<
  Tables<"daily_deposit_bonus_claims">,
  "deposit_day" | "approved_deposit_total" | "bonus_amount" | "wallet_credit_id" | "created_at"
>;
type NewbieBonusClaim = Pick<
  Tables<"newbie_deposit_bonus_claims">,
  "approved_deposit_total" | "bonus_amount" | "wallet_credit_id" | "created_at"
>;

const categories: { id: TaskCategory; label: string }[] = [
  { id: "newbie", label: "Newbie Tasks" },
  { id: "team", label: "Team Growth" },
  { id: "daily", label: "Daily Tasks" },
];

function money(cents: number): string {
  return formatInrCents(BigInt(Math.max(0, Math.round(cents))));
}

function dateLabel(day: string, today: string): string {
  if (day === today) return "Today";
  if (day === previousCalendarDay(today)) return "Yesterday";
  return new Intl.DateTimeFormat("en-IN", {
    timeZone: "Asia/Kolkata",
    day: "numeric",
    month: "short",
    year: "numeric",
  }).format(new Date(`${day}T12:00:00+05:30`));
}

async function loadClaims(userId: string, days: string[]): Promise<DailyBonusClaim[]> {
  const { data, error } = await supabase
    .from("daily_deposit_bonus_claims")
    .select("deposit_day, approved_deposit_total, bonus_amount, wallet_credit_id, created_at")
    .eq("user_id", userId)
    .in("deposit_day", days)
    .order("deposit_day", { ascending: false });
  if (error) throw error;
  return data;
}

async function loadNewbieClaim(userId: string): Promise<NewbieBonusClaim | null> {
  const { data, error } = await supabase
    .from("newbie_deposit_bonus_claims")
    .select("approved_deposit_total, bonus_amount, wallet_credit_id, created_at")
    .eq("user_id", userId)
    .maybeSingle();
  if (error) throw error;
  return data;
}

function TaskCard({
  label,
  title,
  description,
  reward = "Not configured",
  rules,
  action,
}: {
  label: string;
  title: string;
  description: string;
  reward?: string;
  rules: string;
  action?: ReactNode;
}) {
  const [rulesOpen, setRulesOpen] = useState(false);

  return (
    <article className="rounded-[22px] bg-card p-5 shadow-[var(--shadow-card)] sm:p-6">
      <div className="mb-3 flex items-center justify-between gap-3">
        <span className="text-xs font-bold uppercase tracking-wide text-sky">• {label}</span>
        <span className="rounded-full bg-secondary px-3 py-1 text-xs font-medium text-muted-foreground">
          Not active
        </span>
      </div>
      <h2 className="text-lg font-semibold">{title}</h2>
      <p className="mt-1.5 text-sm leading-6 text-muted-foreground">{description}</p>
      <div className="mt-5 flex flex-wrap items-center justify-between gap-3">
        <div className="flex items-center gap-2 text-sm font-semibold">
          <span className="grid h-8 w-8 place-items-center rounded-full bg-sun/50 text-ink">
            <Star size={17} fill="currentColor" />
          </span>
          <span>{reward}</span>
        </div>
        {action ?? (
          <Button type="button" disabled className="min-w-28 rounded-full">
            Coming soon
          </Button>
        )}
      </div>
      <div className="mt-4 border-t border-border pt-3">
        <button
          type="button"
          className="mx-auto flex items-center gap-2 text-sm font-medium text-sky"
          aria-expanded={rulesOpen}
          onClick={() => setRulesOpen((open) => !open)}
        >
          <CircleHelp size={16} />
          Check Task Rules
          <ChevronDown
            size={16}
            className={rulesOpen ? "rotate-180 transition-transform" : "transition-transform"}
          />
        </button>
        {rulesOpen && (
          <p className="mt-3 rounded-xl bg-muted p-3 text-xs leading-5 text-muted-foreground">
            {rules}
          </p>
        )}
      </div>
    </article>
  );
}

export function TaskRewardsPage() {
  const [category, setCategory] = useState<TaskCategory>("newbie");
  const wallet = useWallet();
  const [today, setToday] = useState(() => indiaCalendarDay(new Date()));
  const [tiers, setTiers] = useState<Tables<"daily_deposit_bonus_tiers">[]>([]);
  const [tiersLoading, setTiersLoading] = useState(true);
  const [tiersError, setTiersError] = useState("");
  const [claims, setClaims] = useState<DailyBonusClaim[]>([]);
  const [claimsLoading, setClaimsLoading] = useState(true);
  const [claimsError, setClaimsError] = useState("");
  const [claimingDay, setClaimingDay] = useState<string | null>(null);
  const [claimMessage, setClaimMessage] = useState("");
  const [claimError, setClaimError] = useState("");
  const [newbieClaim, setNewbieClaim] = useState<NewbieBonusClaim | null>(null);
  const [newbieClaimLoading, setNewbieClaimLoading] = useState(true);
  const [newbieClaimError, setNewbieClaimError] = useState("");
  const [claimingNewbie, setClaimingNewbie] = useState(false);
  const [newbieClaimMessage, setNewbieClaimMessage] = useState("");
  const [newbieClaimActionError, setNewbieClaimActionError] = useState("");

  useEffect(() => {
    const timer = window.setInterval(() => setToday(indiaCalendarDay(new Date())), 60_000);
    return () => window.clearInterval(timer);
  }, []);

  useEffect(() => {
    let active = true;
    async function fetchTiers() {
      const { data, error } = await supabase
        .from("daily_deposit_bonus_tiers")
        .select("threshold_amount, bonus_amount")
        .order("threshold_amount", { ascending: true });
      if (!active) return;
      if (error) {
        setTiersError("Daily bonus tiers could not be loaded. Please try again later.");
      } else {
        setTiers(data);
        setTiersError("");
      }
      setTiersLoading(false);
    }
    void fetchTiers();
    return () => {
      active = false;
    };
  }, []);

  useEffect(() => {
    let active = true;
    if (!wallet.userId) {
      setClaims([]);
      setClaimsLoading(false);
      setClaimsError("");
      return;
    }
    setClaimsLoading(true);
    setClaimsError("");
    void loadClaims(wallet.userId, [today, previousCalendarDay(today)])
      .then((data) => {
        if (active) setClaims(data);
      })
      .catch(() => {
        if (active)
          setClaimsError(
            "Your claim history could not be loaded. Claims are disabled until it can be verified.",
          );
      })
      .finally(() => {
        if (active) setClaimsLoading(false);
      });
    return () => {
      active = false;
    };
  }, [today, wallet.userId]);

  useEffect(() => {
    let active = true;
    if (!wallet.userId) {
      setNewbieClaim(null);
      setNewbieClaimLoading(false);
      setNewbieClaimError("");
      return;
    }
    setNewbieClaimLoading(true);
    setNewbieClaimError("");
    void loadNewbieClaim(wallet.userId)
      .then((claim) => {
        if (active) setNewbieClaim(claim);
      })
      .catch(() => {
        if (active)
          setNewbieClaimError(
            "Your Newbie claim history could not be verified. Claiming is disabled for now.",
          );
      })
      .finally(() => {
        if (active) setNewbieClaimLoading(false);
      });
    return () => {
      active = false;
    };
  }, [wallet.userId]);

  const yesterday = previousCalendarDay(today);
  const approvedTotalCents = useMemo(
    () => approvedDepositTotalCents(wallet.deposits),
    [wallet.deposits],
  );
  const dailyTotals = useMemo(() => {
    const totals = new Map<string, number>();
    for (const deposit of wallet.deposits) {
      if (deposit.status !== "approved" || !deposit.reviewed_at) continue;
      const day = indiaCalendarDay(deposit.reviewed_at);
      totals.set(day, (totals.get(day) ?? 0) + Math.round(Number(deposit.amount) * 100));
    }
    return totals;
  }, [wallet.deposits]);
  const claimsByDay = useMemo(
    () => new Map(claims.map((claim) => [claim.deposit_day, claim])),
    [claims],
  );
  const visibleDays = [today, yesterday];

  async function claimBonus(day: string, bonusCents: number) {
    if (!wallet.userId || claimingDay || claimsLoading || claimsError || tiersError) return;
    setClaimingDay(day);
    setClaimError("");
    setClaimMessage("");
    try {
      const { data, error } = await supabase.rpc("claim_daily_deposit_bonus", {
        _deposit_day: day,
      });
      if (error) throw error;
      if (!data) throw new Error("The bonus claim was not recorded.");
      setClaimMessage(`${money(bonusCents)} daily bonus added to your wallet.`);
      wallet.refresh();
      try {
        setClaims(await loadClaims(wallet.userId, [today, yesterday]));
        setClaimsError("");
      } catch {
        setClaimsError(
          "The bonus was added, but claim history could not be refreshed. Reload the page to verify it.",
        );
      }
    } catch (error) {
      setClaimError(
        error instanceof Error
          ? error.message
          : "The bonus could not be claimed. Please try again.",
      );
    } finally {
      setClaimingDay(null);
    }
  }

  async function claimNewbieBonus() {
    if (
      !wallet.userId ||
      claimingNewbie ||
      newbieClaimLoading ||
      newbieClaimError ||
      !isNewbieDepositBonusEligible(approvedTotalCents)
    )
      return;
    setClaimingNewbie(true);
    setNewbieClaimActionError("");
    setNewbieClaimMessage("");
    try {
      const { data, error } = await supabase.rpc("claim_newbie_deposit_bonus");
      if (error) throw error;
      if (!data) throw new Error("The Newbie bonus claim was not recorded.");
      setNewbieClaimMessage("₹1,000 Newbie bonus added to your wallet.");
      wallet.refresh();
      try {
        setNewbieClaim(await loadNewbieClaim(wallet.userId));
        setNewbieClaimError("");
      } catch {
        setNewbieClaimError(
          "The bonus was added, but claim history could not be refreshed. Reload the page to verify it.",
        );
      }
    } catch (error) {
      setNewbieClaimActionError(
        error instanceof Error
          ? error.message
          : "The Newbie bonus could not be claimed. Please try again.",
      );
    } finally {
      setClaimingNewbie(false);
    }
  }

  return (
    <div className="mx-auto max-w-2xl">
      <header className="mb-6">
        <div className="relative flex min-h-11 items-center justify-center">
          <Button
            type="button"
            variant="ghost"
            size="icon"
            asChild
            className="absolute left-0 text-sky"
          >
            <Link to="/" aria-label="Back to home">
              <ArrowLeft size={22} />
            </Link>
          </Button>
          <h1 className="text-xl font-semibold">Task Rewards</h1>
        </div>
        <p className="mt-3 text-center text-sm text-muted-foreground">
          Track tasks and earn daily deposit rewards
        </p>
        <p className="mt-2 text-center text-xs text-muted-foreground">
          Daily rewards use approved deposits and can be claimed the next day
        </p>
      </header>

      <div
        className="mb-5 grid grid-cols-3 gap-1 rounded-full border border-sky/15 bg-sky/5 p-1"
        role="group"
        aria-label="Task categories"
      >
        {categories.map((item) => (
          <button
            key={item.id}
            id={`task-tab-${item.id}`}
            type="button"
            aria-pressed={category === item.id}
            className={`min-h-11 rounded-full px-2 text-xs font-medium transition-colors sm:text-sm ${
              category === item.id
                ? "bg-card text-sky shadow-[var(--shadow-card)]"
                : "text-muted-foreground hover:text-foreground"
            }`}
            onClick={() => setCategory(item.id)}
          >
            {item.label}
          </button>
        ))}
      </div>

      <section className="space-y-4" aria-live="polite">
        {category === "newbie" &&
          (!wallet.userId && !wallet.loading ? (
            <article className="rounded-[22px] bg-card p-5 text-center shadow-[var(--shadow-card)]">
              <h2 className="font-semibold">Sign in to see your Newbie reward</h2>
              <p className="mt-2 text-sm text-muted-foreground">
                Your approved deposit total and claim history are private to your account.
              </p>
              <Button asChild className="mt-4 rounded-full">
                <Link to="/auth">Sign in</Link>
              </Button>
            </article>
          ) : wallet.loading ? (
            <p className="rounded-xl bg-card p-5 text-center text-sm text-muted-foreground">
              Loading approved deposits…
            </p>
          ) : (
            <article className="rounded-[22px] bg-card p-5 shadow-[var(--shadow-card)] sm:p-6">
              <div className="mb-3 flex items-center justify-between gap-3">
                <span className="text-xs font-bold uppercase tracking-wide text-sky">• Newbie</span>
                <span className="rounded-full bg-secondary px-3 py-1 text-xs font-medium text-muted-foreground">
                  {newbieClaimLoading
                    ? "Checking"
                    : newbieClaim
                      ? "Received"
                      : isNewbieDepositBonusEligible(approvedTotalCents)
                        ? "Ready to claim"
                        : "In progress"}
                </span>
              </div>
              <h2 className="text-lg font-semibold">Deposit ₹50,000 total</h2>
              <p className="mt-1.5 text-sm leading-6 text-muted-foreground">
                Reach ₹50,000 in total approved deposits to claim a one-time ₹1,000 Newbie bonus.
              </p>
              <div className="mt-4">
                <div className="mb-2 flex justify-between text-xs text-muted-foreground">
                  <span>Lifetime approved deposits</span>
                  <span>
                    {money(approvedTotalCents)} / {money(5_000_000)}
                  </span>
                </div>
                <div
                  className="h-2 overflow-hidden rounded-full bg-secondary"
                  role="progressbar"
                  aria-label="Newbie approved deposit progress"
                  aria-valuemin={0}
                  aria-valuemax={5_000_000}
                  aria-valuenow={Math.min(approvedTotalCents, 5_000_000)}
                >
                  <div
                    className="h-full rounded-full bg-sky transition-[width]"
                    style={{
                      width: `${Math.min((approvedTotalCents / 5_000_000) * 100, 100)}%`,
                    }}
                  />
                </div>
              </div>
              {wallet.error && (
                <p role="alert" className="mt-3 text-sm text-destructive">
                  {wallet.error}
                </p>
              )}
              {newbieClaimError && (
                <p role="alert" className="mt-3 text-sm text-destructive">
                  {newbieClaimError}
                </p>
              )}
              {newbieClaimActionError && (
                <p role="alert" className="mt-3 text-sm text-destructive">
                  {newbieClaimActionError}
                </p>
              )}
              {newbieClaimMessage && (
                <p role="status" className="mt-3 text-sm text-primary">
                  {newbieClaimMessage}
                </p>
              )}
              <div className="mt-5 flex flex-wrap items-center justify-between gap-3">
                <div className="flex items-center gap-2 text-sm font-semibold">
                  <span className="grid h-8 w-8 place-items-center rounded-full bg-sun/50 text-ink">
                    <Star size={17} fill="currentColor" />
                  </span>
                  <span>
                    {newbieClaim
                      ? `${money(Math.round(Number(newbieClaim.bonus_amount) * 100))} received`
                      : `${money(NEWBIE_DEPOSIT_BONUS_CENTS)} bonus`}
                  </span>
                </div>
                {newbieClaim ? (
                  <Button type="button" disabled className="min-w-32 rounded-full">
                    Received
                  </Button>
                ) : (
                  <Button
                    type="button"
                    className="min-w-32 rounded-full"
                    disabled={
                      !isNewbieDepositBonusEligible(approvedTotalCents) ||
                      newbieClaimLoading ||
                      Boolean(newbieClaimError) ||
                      Boolean(wallet.error) ||
                      claimingNewbie
                    }
                    onClick={() => void claimNewbieBonus()}
                  >
                    {claimingNewbie
                      ? "Claiming…"
                      : newbieClaimLoading
                        ? "Checking…"
                        : isNewbieDepositBonusEligible(approvedTotalCents)
                          ? "Claim ₹1,000"
                          : "Reach ₹50,000"}
                  </Button>
                )}
              </div>
              <p className="mt-3 text-xs leading-5 text-muted-foreground">
                Only approved deposits count toward the threshold. This one-time task bonus leaves
                existing deposit bonuses unchanged.
              </p>
            </article>
          ))}
        {category === "team" && (
          <TaskCard
            label="Invite"
            title="Invite friends to TataPay"
            description="Share your referral link and view eligible referrals in Refer & Earn."
            reward="Tracked in Refer & Earn"
            rules="Referral rewards follow the active Refer & Earn program. This task preview does not create or award extra rewards."
            action={
              <Button asChild className="min-w-28 rounded-full">
                <Link to="/refer">
                  <UsersRound size={16} />
                  Invite
                </Link>
              </Button>
            }
          />
        )}
        {category === "daily" && (
          <>
            {!wallet.userId && !wallet.loading ? (
              <article className="rounded-[22px] bg-card p-5 text-center shadow-[var(--shadow-card)]">
                <h2 className="font-semibold">Sign in to see your daily rewards</h2>
                <p className="mt-2 text-sm text-muted-foreground">
                  Your approved deposit totals and claim history are private to your account.
                </p>
                <Button asChild className="mt-4 rounded-full">
                  <Link to="/auth">Sign in</Link>
                </Button>
              </article>
            ) : wallet.loading ? (
              <p className="rounded-xl bg-card p-5 text-center text-sm text-muted-foreground">
                Loading approved deposits…
              </p>
            ) : (
              <>
                {wallet.error && (
                  <p
                    role="alert"
                    className="rounded-xl bg-destructive/10 p-3 text-sm text-destructive"
                  >
                    {wallet.error}
                  </p>
                )}
                {tiersError && (
                  <p
                    role="alert"
                    className="rounded-xl bg-destructive/10 p-3 text-sm text-destructive"
                  >
                    {tiersError}
                  </p>
                )}
                {claimsError && (
                  <p
                    role="alert"
                    className="rounded-xl bg-destructive/10 p-3 text-sm text-destructive"
                  >
                    {claimsError}
                  </p>
                )}
                {claimError && (
                  <p
                    role="alert"
                    className="rounded-xl bg-destructive/10 p-3 text-sm text-destructive"
                  >
                    {claimError}
                  </p>
                )}
                {claimMessage && (
                  <p role="status" className="rounded-xl bg-primary/10 p-3 text-sm text-primary">
                    {claimMessage}
                  </p>
                )}

                {visibleDays.map((day) => {
                  const totalCents = dailyTotals.get(day) ?? 0;
                  const tier = getDailyDepositBonusTier(totalCents, tiers);
                  const claim = claimsByDay.get(day);
                  const isToday = day === today;
                  const isPast = day < today;
                  const displayedBonusCents = claim
                    ? Math.round(Number(claim.bonus_amount) * 100)
                    : Math.round(Number(tier?.bonus_amount ?? 0) * 100);
                  const canClaim = Boolean(
                    isPast &&
                    tier &&
                    !claim &&
                    !claimsLoading &&
                    !claimsError &&
                    !tiersLoading &&
                    !tiersError &&
                    !wallet.error,
                  );

                  return (
                    <article
                      key={day}
                      className="rounded-[22px] bg-card p-5 shadow-[var(--shadow-card)] sm:p-6"
                    >
                      <div className="mb-3 flex items-center justify-between gap-3">
                        <span className="text-xs font-bold uppercase tracking-wide text-sky">
                          • {dateLabel(day, today)}
                        </span>
                        <span className="rounded-full bg-secondary px-3 py-1 text-xs font-medium text-muted-foreground">
                          {isToday
                            ? "In progress"
                            : claim
                              ? "Received"
                              : tier
                                ? "Ready to claim"
                                : "No bonus"}
                        </span>
                      </div>
                      <h2 className="text-lg font-semibold">Daily Deposit Bonus</h2>
                      <p className="mt-1.5 text-sm leading-6 text-muted-foreground">
                        Approved INR deposits on {dateLabel(day, today).toLowerCase()} (India time)
                      </p>

                      <div className="mt-4">
                        <div className="mb-2 flex justify-between text-xs text-muted-foreground">
                          <span>Approved deposits</span>
                          <span>
                            {money(totalCents)} / {money(10_000_000)}
                          </span>
                        </div>
                        <div
                          className="h-2 overflow-hidden rounded-full bg-secondary"
                          role="progressbar"
                          aria-label={`${dateLabel(day, today)} approved deposit progress`}
                          aria-valuemin={0}
                          aria-valuemax={10_000_000}
                          aria-valuenow={Math.min(totalCents, 10_000_000)}
                        >
                          <div
                            className="h-full rounded-full bg-sky transition-[width]"
                            style={{ width: `${Math.min((totalCents / 10_000_000) * 100, 100)}%` }}
                          />
                        </div>
                      </div>

                      <div className="mt-5 flex flex-wrap items-center justify-between gap-3">
                        <div className="flex items-center gap-2 text-sm font-semibold">
                          <span className="grid h-8 w-8 place-items-center rounded-full bg-sun/50 text-ink">
                            <Star size={17} fill="currentColor" />
                          </span>
                          <span>
                            {claim
                              ? `${money(displayedBonusCents)} received`
                              : tier
                                ? `${money(displayedBonusCents)} tier reward`
                                : "No tier reached"}
                          </span>
                        </div>
                        {canClaim ? (
                          <Button
                            type="button"
                            className="min-w-32 rounded-full"
                            disabled={claimingDay !== null}
                            onClick={() => void claimBonus(day, displayedBonusCents)}
                          >
                            {claimingDay === day
                              ? "Claiming…"
                              : `Claim ${money(displayedBonusCents)}`}
                          </Button>
                        ) : (
                          <Button type="button" disabled className="min-w-32 rounded-full">
                            {claim
                              ? "Received"
                              : isToday
                                ? "Claim tomorrow"
                                : tier && claimsLoading
                                  ? "Checking…"
                                  : "Not eligible"}
                          </Button>
                        )}
                      </div>
                      {isToday && (
                        <p className="mt-3 text-xs leading-5 text-muted-foreground">
                          If today’s approved deposits reach a tier, claim its bonus tomorrow. This
                          bonus is extra to existing deposit bonuses.
                        </p>
                      )}
                    </article>
                  );
                })}

                {claimsLoading && (
                  <p className="text-center text-xs text-muted-foreground">
                    Checking claim history…
                  </p>
                )}
              </>
            )}

            <article className="rounded-[22px] bg-card p-5 shadow-[var(--shadow-card)] sm:p-6">
              <h2 className="text-lg font-semibold">Daily bonus tiers</h2>
              <p className="mt-1.5 text-sm leading-6 text-muted-foreground">
                Your highest qualifying approved-deposit total for one India calendar day sets one
                bonus.
              </p>
              {tiersLoading ? (
                <p className="mt-4 text-sm text-muted-foreground">Loading bonus tiers…</p>
              ) : tiers.length > 0 ? (
                <div className="mt-4 overflow-x-auto">
                  <table className="w-full min-w-[380px] text-left text-sm">
                    <thead>
                      <tr className="border-b border-border text-muted-foreground">
                        <th scope="col" className="px-2 py-2 font-medium">
                          Daily approved deposits
                        </th>
                        <th scope="col" className="px-2 py-2 text-right font-medium">
                          Wallet bonus
                        </th>
                      </tr>
                    </thead>
                    <tbody>
                      {tiers.map((tier) => (
                        <tr
                          key={tier.threshold_amount}
                          className="border-b border-border last:border-0"
                        >
                          <td className="px-2 py-2">
                            {money(Math.round(Number(tier.threshold_amount) * 100))}+
                          </td>
                          <td className="px-2 py-2 text-right font-semibold text-sky">
                            {money(Math.round(Number(tier.bonus_amount) * 100))}
                          </td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>
              ) : (
                <p className="mt-4 text-sm text-muted-foreground">
                  Bonus tiers are temporarily unavailable.
                </p>
              )}
              <p className="mt-3 text-xs leading-5 text-muted-foreground">
                Only approved deposits count. The day is based on the approval time in India, and
                the bonus is claimable the following day. Only yesterday’s reward can be claimed;
                older unclaimed daily rewards expire.
              </p>
            </article>
          </>
        )}
      </section>

      <div className="mt-5 flex items-start gap-2 rounded-xl border border-border bg-card/70 p-3 text-xs leading-5 text-muted-foreground">
        <Gift size={16} className="mt-0.5 shrink-0 text-sky" />
        <p>
          Daily tier bonuses are separate from existing deposit bonuses and are added to your wallet
          only after the server verifies your claim.
        </p>
      </div>
    </div>
  );
}
