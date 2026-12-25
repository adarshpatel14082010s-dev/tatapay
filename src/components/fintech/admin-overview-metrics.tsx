import { useEffect, useState } from "react";
import { ArrowDownLeft, ArrowUpRight, UsersRound, Wallet } from "lucide-react";
import { supabase } from "@/integrations/supabase/client";

type DashboardSummary = {
  registered_users: number;
  today_approved_deposit_total: number;
  pending_deposits_count: number;
  pending_deposits_amount: number;
  pending_withdrawals_count: number;
  pending_withdrawals_amount: number;
  wallet_liability: number;
};

const money = (amount: number) =>
  `₹${amount.toLocaleString("en-IN", {
    minimumFractionDigits: 2,
    maximumFractionDigits: 2,
  })}`;

export function AdminOverviewMetrics() {
  const [summary, setSummary] = useState<DashboardSummary | null>(null);
  const [error, setError] = useState("");

  useEffect(() => {
    let active = true;
    let loading = false;

    async function refreshSummary() {
      if (loading) return;
      loading = true;
      try {
        const { data, error: rpcError } = await supabase.rpc("admin_get_dashboard_summary");
        if (rpcError) throw rpcError;
        const row = data?.[0];
        if (!row) throw new Error("The dashboard summary returned no data.");
        const nextSummary: DashboardSummary = {
          registered_users: Number(row.registered_users),
          today_approved_deposit_total: Number(row.today_approved_deposit_total),
          pending_deposits_count: Number(row.pending_deposits_count),
          pending_deposits_amount: Number(row.pending_deposits_amount),
          pending_withdrawals_count: Number(row.pending_withdrawals_count),
          pending_withdrawals_amount: Number(row.pending_withdrawals_amount),
          wallet_liability: Number(row.wallet_liability),
        };
        if (Object.values(nextSummary).some((value) => !Number.isFinite(value))) {
          throw new Error("The dashboard summary returned an invalid value.");
        }
        if (active) {
          setSummary(nextSummary);
          setError("");
        }
      } catch (cause) {
        if (active) {
          setSummary(null);
          setError(cause instanceof Error ? cause.message : "Could not load admin overview data.");
        }
      } finally {
        loading = false;
      }
    }

    void refreshSummary();
    const timer = window.setInterval(() => {
      void refreshSummary();
    }, 60000);
    return () => {
      active = false;
      window.clearInterval(timer);
    };
  }, []);

  const metrics = [
    {
      label: "Registered users",
      value: summary ? summary.registered_users.toLocaleString("en-IN") : "—",
      icon: UsersRound,
      tone: "",
      note: "All profiles",
    },
    {
      label: "Today's approved deposits",
      value: summary ? money(summary.today_approved_deposit_total) : "—",
      icon: ArrowDownLeft,
      tone: "blue",
      note: "Approved today · IST",
    },
    {
      label: "Pending deposits",
      value: summary
        ? `${summary.pending_deposits_count.toLocaleString("en-IN")} · ${money(summary.pending_deposits_amount)}`
        : "—",
      icon: ArrowDownLeft,
      tone: "blue",
      note: "Requests · amount",
    },
    {
      label: "Pending withdrawals",
      value: summary
        ? `${summary.pending_withdrawals_count.toLocaleString("en-IN")} · ${money(summary.pending_withdrawals_amount)}`
        : "—",
      icon: ArrowUpRight,
      tone: "yellow",
      note: "Requests · amount",
    },
    {
      label: "User wallet liability",
      value: summary ? money(summary.wallet_liability) : "—",
      icon: Wallet,
      tone: "",
      note: "Includes pending payouts",
    },
  ];

  return (
    <>
      {error && (
        <p className="mb-3 text-sm text-destructive" role="alert">
          Admin overview data is unavailable: {error}
        </p>
      )}
      <div className="admin-metrics">
        {metrics.map((metric) => (
          <article key={metric.label} className="admin-metric">
            <span className={`icon-tile ${metric.tone}`}>
              <metric.icon size={20} />
            </span>
            <p>{metric.label}</p>
            <strong>{metric.value}</strong>
            <small>{metric.note}</small>
          </article>
        ))}
      </div>
    </>
  );
}
