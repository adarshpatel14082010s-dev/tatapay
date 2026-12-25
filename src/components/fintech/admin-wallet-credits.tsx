import { useState, type FormEvent } from "react";
import { Button } from "@/components/ui/button";
import { supabase } from "@/integrations/supabase/client";

type CreditUser = {
  user_id: string;
  unique_id: string;
  phone: string | null;
};

type CreditHistoryRow = {
  id: string;
  amount: number;
  reason: string;
  created_by: string;
  created_at: string;
};

export function AdminWalletCredits() {
  const [uniqueId, setUniqueId] = useState("");
  const [user, setUser] = useState<CreditUser | null>(null);
  const [history, setHistory] = useState<CreditHistoryRow[]>([]);
  const [amount, setAmount] = useState("");
  const [reason, setReason] = useState("");
  const [requestId, setRequestId] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const [success, setSuccess] = useState("");

  async function findUser(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setBusy(true);
    setError("");
    setSuccess("");
    setUser(null);
    setHistory([]);
    try {
      const { data, error: lookupError } = await supabase.rpc("admin_find_user_for_wallet_credit", {
        _unique_id: uniqueId.trim(),
      });
      if (lookupError) {
        setError(lookupError.message);
        return;
      }
      const found = data?.[0];
      if (!found) {
        setError("No user was found with that TataPay ID.");
        return;
      }
      const { data: rows, error: historyError } = await supabase
        .from("wallet_credits")
        .select("id, amount, reason, created_by, created_at")
        .eq("user_id", found.user_id)
        .order("created_at", { ascending: false })
        .limit(10);
      if (historyError) {
        setError(`User found, but credit history could not be loaded: ${historyError.message}`);
        return;
      }
      setUser(found);
      setHistory(rows ?? []);
      setRequestId("");
      setAmount("");
      setReason("");
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : "Could not search for that user.");
    } finally {
      setBusy(false);
    }
  }

  async function addCredit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (!user) return;
    const creditAmount = Number(amount);
    const normalizedReason = reason.trim();
    if (!Number.isFinite(creditAmount) || creditAmount <= 0 || creditAmount > 10000000) {
      setError("Enter an amount greater than ₹0 and no more than ₹10,000,000.");
      return;
    }
    if (normalizedReason.length < 3 || normalizedReason.length > 500) {
      setError("Enter a reason between 3 and 500 characters.");
      return;
    }
    if (
      !window.confirm(
        `Add ₹${creditAmount.toLocaleString("en-IN")} to ${user.unique_id}'s withdrawable wallet balance?`,
      )
    )
      return;

    const id = requestId || crypto.randomUUID();
    setRequestId(id);
    setBusy(true);
    setError("");
    setSuccess("");
    try {
      const { data, error: creditError } = await supabase.rpc("admin_add_wallet_credit", {
        _request_id: id,
        _user_id: user.user_id,
        _amount: creditAmount,
        _reason: normalizedReason,
      });
      if (creditError) {
        setError(creditError.message);
        return;
      }
      if (!data) {
        setError(
          "The credit request returned no ledger ID. Check the user’s credit history before retrying.",
        );
        return;
      }

      setSuccess(`₹${creditAmount.toLocaleString("en-IN")} was credited to ${user.unique_id}.`);
      setAmount("");
      setReason("");
      setRequestId("");
      const { data: rows, error: historyError } = await supabase
        .from("wallet_credits")
        .select("id, amount, reason, created_by, created_at")
        .eq("user_id", user.user_id)
        .order("created_at", { ascending: false })
        .limit(10);
      if (historyError) {
        setError(
          `Credit ${data} was saved, but the history could not be refreshed: ${historyError.message}`,
        );
      } else {
        setHistory(rows ?? []);
      }
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : "Could not record the wallet credit.");
    } finally {
      setBusy(false);
    }
  }

  return (
    <section className="admin-section space-y-5">
      <div>
        <h2 className="text-base font-semibold">Manual wallet credit</h2>
        <p className="mt-1 text-sm text-muted-foreground">
          Use only after verifying the user’s bank debit. Credits are immediately added to
          withdrawable balance and do not count as deposits or bonuses.
        </p>
      </div>
      <form onSubmit={findUser} className="flex flex-col gap-3 sm:flex-row">
        <label className="flex-1 text-sm font-medium">
          TataPay user ID
          <input
            className="mt-1 w-full rounded-md border bg-background px-3 py-2 font-normal"
            value={uniqueId}
            onChange={(event) => setUniqueId(event.target.value)}
            maxLength={32}
            placeholder="e.g. MP1234ABCD"
            required
            disabled={busy}
          />
        </label>
        <Button type="submit" className="self-end" disabled={busy}>
          {busy ? "Please wait…" : "Find user"}
        </Button>
      </form>

      {user && (
        <div className="rounded-xl border bg-card p-4">
          <h3 className="font-semibold">{user.unique_id}</h3>
          <p className="mt-1 text-sm text-muted-foreground">
            Mobile: {user.phone || "Not available"}
          </p>
          <form onSubmit={addCredit} className="mt-4 grid gap-3 sm:grid-cols-2">
            <label className="text-sm font-medium">
              Credit amount (₹)
              <input
                className="mt-1 w-full rounded-md border bg-background px-3 py-2 font-normal"
                type="number"
                min="0.01"
                max="10000000"
                step="0.01"
                value={amount}
                onChange={(event) => {
                  setAmount(event.target.value);
                  setRequestId("");
                }}
                required
                disabled={busy}
              />
            </label>
            <label className="text-sm font-medium sm:col-span-2">
              Reason / bank transaction reference
              <textarea
                className="mt-1 w-full rounded-md border bg-background px-3 py-2 font-normal"
                value={reason}
                onChange={(event) => {
                  setReason(event.target.value);
                  setRequestId("");
                }}
                minLength={3}
                maxLength={500}
                rows={3}
                required
                disabled={busy}
              />
            </label>
            <Button type="submit" className="sm:col-span-2 sm:justify-self-start" disabled={busy}>
              {busy ? "Recording…" : "Credit withdrawable balance"}
            </Button>
          </form>
        </div>
      )}

      {error && (
        <p role="alert" className="text-sm text-destructive">
          {error}
        </p>
      )}
      {success && (
        <p role="status" className="text-sm text-primary">
          {success}
        </p>
      )}

      {user && (
        <div>
          <h3 className="mb-2 text-sm font-semibold">Recent wallet credits</h3>
          {history.length === 0 ? (
            <p className="text-sm text-muted-foreground">
              No wallet credits recorded for this user.
            </p>
          ) : (
            <div className="divide-y rounded-lg border">
              {history.map((row) => (
                <div
                  key={row.id}
                  className="flex flex-col gap-1 p-3 text-sm sm:flex-row sm:items-start sm:justify-between"
                >
                  <div>
                    <strong>
                      ₹
                      {Number(row.amount).toLocaleString("en-IN", {
                        minimumFractionDigits: 2,
                        maximumFractionDigits: 2,
                      })}
                    </strong>
                    <p className="text-muted-foreground">{row.reason}</p>
                    <p className="text-xs text-muted-foreground">Recorded by: {row.created_by}</p>
                  </div>
                  <time className="text-xs text-muted-foreground">
                    {new Date(row.created_at).toLocaleString("en-IN")}
                  </time>
                </div>
              ))}
            </div>
          )}
        </div>
      )}
    </section>
  );
}
