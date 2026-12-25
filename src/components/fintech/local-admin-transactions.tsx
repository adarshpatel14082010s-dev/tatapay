import { useEffect, useState } from "react";
import { Link } from "@tanstack/react-router";
import { ArrowLeft, Check, Image as ImageIcon, ShieldCheck, X } from "lucide-react";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogTitle } from "@/components/ui/dialog";
import { supabase } from "@/integrations/supabase/client";
import logo from "@/assets/tatapay-logo.png";

const pageSize = 25;

type Transaction = {
  transaction_id: string;
  transaction_type: string;
  customer_id: string;
  counterparty_id: string | null;
  amount: number;
  status: string;
  created_at: string;
  reference: string | null;
  payment_method: string | null;
  proof_path: string | null;
};

export function LocalAdminTransactions() {
  const [access, setAccess] = useState<"checking" | "allowed" | "denied">("checking");
  const [rows, setRows] = useState<Transaction[]>([]);
  const [offset, setOffset] = useState(0);
  const [hasNext, setHasNext] = useState(false);
  const [loading, setLoading] = useState(false);
  const [revision, setRevision] = useState(0);
  const [busyTransaction, setBusyTransaction] = useState<string | null>(null);
  const [proofUrl, setProofUrl] = useState<string | null>(null);
  const [error, setError] = useState("");

  useEffect(() => {
    let active = true;
    void (async () => {
      try {
        const { data: userData, error: userError } = await supabase.auth.getUser();
        if (userError) throw userError;
        if (!userData.user) {
          if (active) setAccess("denied");
          return;
        }

        const { data, error: accessError } = await supabase.rpc("local_admin_has_access");
        if (accessError) throw accessError;
        if (active) setAccess(data ? "allowed" : "denied");
      } catch (cause) {
        if (!active) return;
        setAccess("denied");
        setError(cause instanceof Error ? cause.message : "Could not verify local admin access.");
      }
    })();
    return () => {
      active = false;
    };
  }, []);

  useEffect(() => {
    if (access !== "allowed") return;
    let active = true;
    setLoading(true);
    setError("");

    void (async () => {
      const { data, error: queryError } = await supabase.rpc("local_admin_list_transactions", {
        _limit: pageSize + 1,
        _offset: offset,
      });
      if (!active) return;
      if (queryError) {
        setRows([]);
        setHasNext(false);
        setError(queryError.message);
      } else {
        const transactions = data ?? [];
        setRows(transactions.slice(0, pageSize));
        setHasNext(transactions.length > pageSize);
      }
      setLoading(false);
    })();

    return () => {
      active = false;
    };
  }, [access, offset, revision]);

  async function reviewDeposit(transaction: Transaction, approve: boolean) {
    if (transaction.transaction_type !== "Deposit" || transaction.status !== "pending") return;
    if (
      !confirm(
        approve
          ? "Confirm that you verified the payment proof and received the deposit before accepting."
          : "Decline this deposit request?",
      )
    ) {
      return;
    }

    setBusyTransaction(transaction.transaction_id);
    setError("");
    const { error: reviewError } = await supabase.rpc("review_deposit", {
      _id: transaction.transaction_id,
      _approve: approve,
    });
    if (reviewError) {
      setError(reviewError.message);
    } else {
      setRevision((value) => value + 1);
    }
    setBusyTransaction(null);
  }

  async function viewProof(path: string | null) {
    if (!path) return;
    setError("");
    const { data, error: proofError } = await supabase.storage
      .from("deposit-proofs")
      .createSignedUrl(path, 300);
    if (proofError) {
      setError(proofError.message);
      return;
    }
    setProofUrl(data.signedUrl);
  }

  if (access !== "allowed") {
    return (
      <main className="flex min-h-screen items-center justify-center bg-background p-6">
        <section className="w-full max-w-md rounded-2xl border bg-card p-6 text-center shadow-sm">
          <ShieldCheck className="mx-auto mb-3 text-primary" size={30} />
          <h1 className="text-lg font-semibold">
            {access === "checking" ? "Checking local admin access…" : "Local admin access required"}
          </h1>
          <p className="mt-2 text-sm text-muted-foreground">
            {error || "Sign in with an account that has been assigned local admin access."}
          </p>
          {access === "denied" && (
            <Button asChild className="mt-5 w-full">
              <Link to="/auth">Sign in</Link>
            </Button>
          )}
        </section>
      </main>
    );
  }

  return (
    <div className="min-h-screen bg-background">
      <header className="admin-header mx-auto max-w-6xl">
        <Link to="/" className="brand" aria-label="TataPay home">
          <img src={logo} alt="" width={36} height={36} className="brand-logo" />
          tatapay<span className="text-primary">.</span>
        </Link>
        <span className="admin-preview">
          <ShieldCheck size={14} />
          Read-only
        </span>
      </header>
      <main className="admin-main mx-auto max-w-6xl">
        <div className="admin-page-heading">
          <div>
            <p className="eyebrow">TATAPAY / LOCAL ADMIN</p>
            <h1 className="page-title">Transactions</h1>
          </div>
          <Link to="/my" className="admin-return">
            <ArrowLeft size={17} />
            Back to app
          </Link>
        </div>
        <p className="mb-4 text-sm text-muted-foreground">
          Only transactions created from your access start time are shown. Older transactions and
          transaction controls are not available in this panel.
        </p>
        {error && (
          <p className="mb-3 text-sm text-destructive" role="alert">
            Transactions could not be loaded: {error}
          </p>
        )}
        <div className="admin-table-scroll">
          <table className="admin-table">
            <thead>
              <tr>
                <th>Type</th>
                <th>TataPay ID</th>
                <th>Other party</th>
                <th>Reference</th>
                <th>Payment method</th>
                <th>Amount</th>
                <th>Status</th>
                <th>Timestamp</th>
                <th>Proof</th>
                <th>Actions</th>
              </tr>
            </thead>
            <tbody>
              {loading ? (
                <tr>
                  <td colSpan={10}>Loading transactions…</td>
                </tr>
              ) : error ? (
                <tr>
                  <td colSpan={10}>Transaction records are unavailable.</td>
                </tr>
              ) : rows.length === 0 ? (
                <tr>
                  <td colSpan={10}>
                    <div className="admin-empty">
                      <h2>No transactions available</h2>
                      <p>
                        Transactions created after local admin access is granted will appear here.
                      </p>
                    </div>
                  </td>
                </tr>
              ) : (
                rows.map((transaction) => (
                  <tr key={`${transaction.transaction_type}-${transaction.transaction_id}`}>
                    <td>{transaction.transaction_type}</td>
                    <td>{transaction.customer_id}</td>
                    <td>{transaction.counterparty_id || "—"}</td>
                    <td className="break-all">{transaction.reference || "—"}</td>
                    <td className="capitalize">{transaction.payment_method || "—"}</td>
                    <td>
                      ₹
                      {Number(transaction.amount).toLocaleString("en-IN", {
                        minimumFractionDigits: 2,
                        maximumFractionDigits: 2,
                      })}
                    </td>
                    <td className="capitalize">{transaction.status.toLowerCase()}</td>
                    <td>{new Date(transaction.created_at).toLocaleString("en-IN")}</td>
                    <td>
                      {transaction.transaction_type === "Deposit" && transaction.proof_path ? (
                        <Button
                          size="sm"
                          variant="outline"
                          onClick={() => void viewProof(transaction.proof_path)}
                        >
                          <ImageIcon />
                          View
                        </Button>
                      ) : (
                        "—"
                      )}
                    </td>
                    <td>
                      {transaction.transaction_type === "Deposit" &&
                      transaction.status === "pending" &&
                      transaction.proof_path ? (
                        <div className="flex min-w-32 flex-col gap-2">
                          <Button
                            size="sm"
                            disabled={busyTransaction !== null}
                            onClick={() => void reviewDeposit(transaction, true)}
                          >
                            <Check />
                            Accept
                          </Button>
                          <Button
                            size="sm"
                            variant="destructive"
                            disabled={busyTransaction !== null}
                            onClick={() => void reviewDeposit(transaction, false)}
                          >
                            <X />
                            Decline
                          </Button>
                        </div>
                      ) : transaction.transaction_type === "Deposit" &&
                        transaction.status === "pending" ? (
                        <span className="text-xs text-muted-foreground">Awaiting proof</span>
                      ) : (
                        "—"
                      )}
                    </td>
                  </tr>
                ))
              )}
            </tbody>
          </table>
        </div>
        <div className="mt-4 flex items-center justify-between">
          <Button
            variant="outline"
            disabled={loading || offset === 0}
            onClick={() => setOffset((value) => Math.max(0, value - pageSize))}
          >
            Previous
          </Button>
          <span className="text-xs text-muted-foreground">Page {offset / pageSize + 1}</span>
          <Button
            variant="outline"
            disabled={loading || !hasNext}
            onClick={() => setOffset((value) => value + pageSize)}
          >
            Next
          </Button>
        </div>
      </main>
      <Dialog open={proofUrl !== null} onOpenChange={(open) => !open && setProofUrl(null)}>
        <DialogContent>
          <DialogTitle>Deposit proof</DialogTitle>
          <DialogDescription>
            Review the submitted payment proof before accepting.
          </DialogDescription>
          {proofUrl && (
            <img
              src={proofUrl}
              alt="Deposit payment proof"
              className="max-h-[70vh] w-full object-contain"
            />
          )}
        </DialogContent>
      </Dialog>
    </div>
  );
}
