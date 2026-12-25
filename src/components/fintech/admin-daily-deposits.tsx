import { useEffect, useState } from "react";
import { Bar, BarChart, CartesianGrid, ResponsiveContainer, Tooltip, XAxis, YAxis } from "recharts";
import { supabase } from "@/integrations/supabase/client";

type DailyDeposit = {
  deposit_day: string;
  label: string;
  total_amount: number;
};

const dateLabel = new Intl.DateTimeFormat("en-IN", {
  day: "numeric",
  month: "short",
  timeZone: "UTC",
});
const fullDateLabel = new Intl.DateTimeFormat("en-IN", {
  day: "numeric",
  month: "short",
  year: "numeric",
  timeZone: "UTC",
});

const formatDate = (date: string) => dateLabel.format(new Date(`${date}T00:00:00Z`));
const formatFullDate = (date: string) => fullDateLabel.format(new Date(`${date}T00:00:00Z`));

export function AdminDailyDeposits() {
  const [deposits, setDeposits] = useState<DailyDeposit[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState("");

  useEffect(() => {
    let active = true;
    let running = false;

    async function loadDailyDeposits() {
      if (running) return;
      running = true;
      try {
        const { data, error: queryError } = await supabase.rpc(
          "admin_get_daily_approved_deposits",
          { _days: 30 },
        );
        if (queryError) throw queryError;
        if (!data) throw new Error("The daily deposit report returned no data.");
        const rows = data.map((row) => {
          const amount = Number(row.total_amount);
          if (!Number.isFinite(amount)) {
            throw new Error("The daily deposit report returned an invalid amount.");
          }
          return {
            deposit_day: row.deposit_day,
            label: formatDate(row.deposit_day),
            total_amount: amount,
          };
        });
        if (active) {
          setDeposits(rows);
          setError("");
        }
      } catch (cause) {
        if (active) {
          setDeposits([]);
          setError(cause instanceof Error ? cause.message : "Could not load daily deposits.");
        }
      } finally {
        if (active) setLoading(false);
        running = false;
      }
    }

    void loadDailyDeposits();
    const timer = window.setInterval(() => {
      void loadDailyDeposits();
    }, 60000);
    return () => {
      active = false;
      window.clearInterval(timer);
    };
  }, []);

  return (
    <section className="admin-section">
      <div className="section-heading">
        <div>
          <h2>Daily approved deposits</h2>
          <p className="mt-1 text-xs text-muted-foreground">
            Last 30 days · grouped by approval date in IST
          </p>
        </div>
      </div>
      {error && (
        <p className="mb-3 text-sm text-destructive" role="alert">
          Daily deposit report is unavailable: {error}
        </p>
      )}
      {loading && deposits.length === 0 ? (
        <p className="py-12 text-center text-sm text-muted-foreground">
          Loading daily deposit report…
        </p>
      ) : !error && deposits.length > 0 ? (
        <div className="h-72 w-full" aria-label="Daily approved deposits for the last 30 days">
          <ResponsiveContainer width="100%" height="100%">
            <BarChart data={deposits} margin={{ top: 8, right: 12, left: 8, bottom: 0 }}>
              <CartesianGrid strokeDasharray="3 3" vertical={false} />
              <XAxis dataKey="label" interval={4} tick={{ fontSize: 11 }} />
              <YAxis
                width={76}
                tick={{ fontSize: 11 }}
                tickFormatter={(value) => `₹${Number(value).toLocaleString("en-IN")}`}
              />
              <Tooltip
                labelFormatter={(_, payload) =>
                  payload?.[0]?.payload?.deposit_day
                    ? formatFullDate(payload[0].payload.deposit_day)
                    : ""
                }
                formatter={(value) => [
                  `₹${Number(value).toLocaleString("en-IN", {
                    minimumFractionDigits: 2,
                    maximumFractionDigits: 2,
                  })}`,
                  "Approved deposits",
                ]}
              />
              <Bar dataKey="total_amount" fill="var(--primary)" radius={[4, 4, 0, 0]} />
            </BarChart>
          </ResponsiveContainer>
        </div>
      ) : null}
    </section>
  );
}
