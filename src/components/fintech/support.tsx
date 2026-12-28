import { Link } from "@tanstack/react-router";
import { useEffect, useState, type FormEvent } from "react";
import { ArrowLeft, ArrowUpRight, CircleHelp, Instagram, Send } from "lucide-react";
import { Button } from "@/components/ui/button";
import { usePlatformSettings } from "@/hooks/use-platform-settings";
import { supabase } from "@/lib/db";
import type { Tables } from "@/lib/database-schema";
import {
  INSTAGRAM_ANNOUNCEMENTS_URL,
  PREVIOUS_TELEGRAM_SUPPORT_URL,
  TELEGRAM_SUPPORT_URL,
} from "@/lib/support";

type SupportReport = Pick<
  Tables<"support_reports">,
  "id" | "issue_type" | "transaction_reference" | "description" | "status" | "created_at"
>;
type ReportIssueType = "deposit" | "withdrawal";

const reportStatusLabels: Record<string, string> = {
  submitted: "Submitted",
  in_review: "In review",
  resolved: "Resolved",
  rejected: "Rejected",
};

export function SupportPage() {
  const { settings, error } = usePlatformSettings();
  const faqs = settings?.faqs.filter((faq) => faq.question.trim() && faq.answer.trim()) ?? [];
  const [userId, setUserId] = useState<string | null>(null);
  const [authLoading, setAuthLoading] = useState(true);
  const [authError, setAuthError] = useState("");
  const [reports, setReports] = useState<SupportReport[]>([]);
  const [reportsLoading, setReportsLoading] = useState(false);
  const [reportsError, setReportsError] = useState("");
  const [issueType, setIssueType] = useState<ReportIssueType | "">("");
  const [transactionReference, setTransactionReference] = useState("");
  const [description, setDescription] = useState("");
  const [submitting, setSubmitting] = useState(false);
  const [submitError, setSubmitError] = useState("");
  const [submitSuccess, setSubmitSuccess] = useState("");

  useEffect(() => {
    let active = true;
    const {
      data: { subscription },
    } = supabase.auth.onAuthStateChange((_event, session) => {
      if (!active) return;
      setUserId(session?.user.id ?? null);
      setAuthLoading(false);
      setAuthError("");
    });

    void supabase.auth
      .getUser()
      .then(({ data, error: userError }) => {
        if (!active) return;
        if (userError) {
          console.error("Could not verify sign-in on the support page.", userError);
          setAuthError("Could not verify your sign-in. Please refresh and try again.");
        }
        setUserId(data.user?.id ?? null);
        setAuthLoading(false);
      })
      .catch((cause: unknown) => {
        if (!active) return;
        console.error("Could not verify sign-in on the support page.", cause);
        setAuthError("Could not verify your sign-in. Please refresh and try again.");
        setAuthLoading(false);
      });

    return () => {
      active = false;
      subscription.unsubscribe();
    };
  }, []);

  useEffect(() => {
    if (authLoading) return;
    if (!userId) {
      setReports([]);
      setReportsLoading(false);
      setReportsError("");
      return;
    }

    let active = true;
    setReports([]);
    setReportsLoading(true);
    setReportsError("");

    void (async () => {
      try {
        const { data, error: queryError } = await supabase
          .from("support_reports")
          .select("id, issue_type, transaction_reference, description, status, created_at")
          .order("created_at", { ascending: false });
        if (!active) return;
        if (queryError) {
          console.error("Could not load support reports.", queryError);
          setReportsError("Could not load your reports. Please try again later.");
          return;
        }
        setReports(data ?? []);
      } catch (cause) {
        if (!active) return;
        console.error("Could not load support reports.", cause);
        setReportsError("Could not load your reports. Please try again later.");
      } finally {
        if (active) setReportsLoading(false);
      }
    })();

    return () => {
      active = false;
    };
  }, [authLoading, userId]);

  async function submitReport(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setSubmitError("");
    setSubmitSuccess("");

    if (!userId) {
      setSubmitError("Sign in before submitting a report.");
      return;
    }
    if (issueType !== "deposit" && issueType !== "withdrawal") {
      setSubmitError("Choose whether your report is about a deposit or withdrawal.");
      return;
    }

    const trimmedDescription = description.trim();
    const trimmedReference = transactionReference.trim();
    if (trimmedDescription.length < 10 || trimmedDescription.length > 1000) {
      setSubmitError("Describe the issue in 10 to 1,000 characters.");
      return;
    }
    if (trimmedReference.length > 100) {
      setSubmitError("The transaction reference must be 100 characters or fewer.");
      return;
    }

    setSubmitting(true);
    try {
      const { data, error: insertError } = await supabase
        .from("support_reports")
        .insert({
          user_id: userId,
          issue_type: issueType,
          transaction_reference: trimmedReference || null,
          description: trimmedDescription,
        })
        .select("id, issue_type, transaction_reference, description, status, created_at")
        .single();

      if (insertError) throw insertError;
      setReports((current) => [data, ...current]);
      setReportsError("");
      setIssueType("");
      setTransactionReference("");
      setDescription("");
      setSubmitSuccess("Your report was submitted. You can follow its status below.");
    } catch (cause) {
      console.error("Could not submit support report.", cause);
      setSubmitError("Could not submit your report. Please try again.");
    } finally {
      setSubmitting(false);
    }
  }

  return (
    <>
      <header className="support-page-header">
        <Link to="/" className="support-back" aria-label="Back to TataPay">
          <ArrowLeft size={22} />
        </Link>
        <h1>Service</h1>
        <span aria-hidden="true" />
      </header>

      <section className="support-contact-list" aria-label="Support contacts">
        <a
          className="support-contact-card"
          href={TELEGRAM_SUPPORT_URL}
          target="_blank"
          rel="noopener noreferrer"
        >
          <span className="support-contact-icon">
            <Send size={25} />
          </span>
          <span className="support-contact-copy">
            <strong>TataPay Online Customer Support</strong>
            <span>Telegram Online Customer Service</span>
          </span>
          <span className="support-contact-action">
            Contact
            <ArrowUpRight size={16} />
          </span>
        </a>
        <a
          className="support-contact-card"
          href={PREVIOUS_TELEGRAM_SUPPORT_URL}
          target="_blank"
          rel="noopener noreferrer"
        >
          <span className="support-contact-icon">
            <Send size={25} />
          </span>
          <span className="support-contact-copy">
            <strong>TataPay Customer Support</strong>
            <span>Telegram Customer Service</span>
          </span>
          <span className="support-contact-action">
            Contact
            <ArrowUpRight size={16} />
          </span>
        </a>
        <a
          className="support-contact-card"
          href={INSTAGRAM_ANNOUNCEMENTS_URL}
          target="_blank"
          rel="noopener noreferrer"
        >
          <span className="support-contact-icon">
            <Instagram size={25} />
          </span>
          <span className="support-contact-copy">
            <strong>TataPay Official Instagram</strong>
            <span>Official announcements and updates</span>
          </span>
          <span className="support-contact-action">
            Open
            <ArrowUpRight size={16} />
          </span>
        </a>
        {settings?.support_contact &&
          settings.support_contact !== PREVIOUS_TELEGRAM_SUPPORT_URL && (
            <section className="support-contact-card">
              <span className="support-contact-icon">
                <CircleHelp size={25} />
              </span>
              <span className="support-contact-copy">
                <strong>Support information</strong>
                <span className="whitespace-pre-wrap">{settings.support_contact}</span>
              </span>
            </section>
          )}
      </section>

      {error && (
        <p className="error-text support-settings-error" role="alert">
          {error}
        </p>
      )}

      <section className="form-panel mt-5">
        <h2>Report a deposit or withdrawal issue</h2>
        {authLoading ? (
          <p className="text-sm text-muted-foreground" role="status">
            Checking your sign-in…
          </p>
        ) : authError ? (
          <p className="error-text" role="alert">
            {authError}
          </p>
        ) : userId ? (
          <form className="space-y-3" onSubmit={submitReport}>
            <label className="field-label" htmlFor="support-issue-type">
              Issue type
            </label>
            <select
              id="support-issue-type"
              className="form-input"
              value={issueType}
              onChange={(event) => {
                const value = event.target.value;
                setIssueType(value === "deposit" || value === "withdrawal" ? value : "");
              }}
              required
            >
              <option value="">Choose an issue</option>
              <option value="deposit">Deposit</option>
              <option value="withdrawal">Withdrawal</option>
            </select>

            <label className="field-label" htmlFor="support-transaction-reference">
              Transaction or order reference{" "}
              <span className="font-normal text-muted-foreground">(optional)</span>
            </label>
            <input
              id="support-transaction-reference"
              className="form-input"
              value={transactionReference}
              onChange={(event) => setTransactionReference(event.target.value)}
              maxLength={100}
              autoComplete="off"
              placeholder="Enter the transaction or order ID"
            />

            <label className="field-label" htmlFor="support-report-description">
              Describe the issue
            </label>
            <textarea
              id="support-report-description"
              className="min-h-28 w-full rounded-lg border border-border bg-background p-3 text-sm outline-none focus-visible:ring-1 focus-visible:ring-ring"
              value={description}
              onChange={(event) => setDescription(event.target.value)}
              minLength={10}
              maxLength={1000}
              required
              placeholder="Tell us what happened. Do not include passwords or PINs."
            />
            {submitError && (
              <p className="error-text" role="alert">
                {submitError}
              </p>
            )}
            {submitSuccess && (
              <p className="text-sm text-primary" role="status">
                {submitSuccess}
              </p>
            )}
            <Button
              type="submit"
              className="form-submit w-full"
              disabled={submitting || reportsLoading}
            >
              {submitting
                ? "Submitting report…"
                : reportsLoading
                  ? "Loading your reports…"
                  : "Submit report"}
            </Button>
          </form>
        ) : (
          <div className="space-y-3">
            <p className="text-sm text-muted-foreground">
              Sign in to submit a report and check its status.
            </p>
            <Button asChild className="form-submit w-full">
              <Link to="/auth">Sign in</Link>
            </Button>
          </div>
        )}
      </section>

      <section className="support-faqs" aria-labelledby="support-reports-heading">
        <h2 id="support-reports-heading">Your reports</h2>
        {authLoading ? (
          <p className="text-sm text-muted-foreground" role="status">
            Loading your reports…
          </p>
        ) : authError ? null : !userId ? (
          <p className="text-sm text-muted-foreground">Sign in to see your submitted reports.</p>
        ) : reportsLoading ? (
          <p className="text-sm text-muted-foreground" role="status">
            Loading your reports…
          </p>
        ) : reportsError ? (
          <p className="error-text" role="alert">
            {reportsError}
          </p>
        ) : reports.length === 0 ? (
          <p className="text-sm text-muted-foreground">You haven’t submitted any reports yet.</p>
        ) : (
          reports.map((report) => (
            <article className="support-faq-card" key={report.id}>
              <div className="mb-2 flex flex-wrap items-center justify-between gap-2">
                <h3>{report.issue_type === "deposit" ? "Deposit issue" : "Withdrawal issue"}</h3>
                <span className="rounded-full bg-muted px-3 py-1 text-xs text-muted-foreground">
                  {reportStatusLabels[report.status] ?? report.status}
                </span>
              </div>
              <p>{report.description}</p>
              {report.transaction_reference && (
                <p className="mt-2 text-xs">Reference: {report.transaction_reference}</p>
              )}
              <p className="mt-2 text-xs">
                Submitted {new Date(report.created_at).toLocaleString("en-IN")}
              </p>
            </article>
          ))
        )}
      </section>

      {faqs.length > 0 && (
        <section className="support-faqs">
          <h2>Frequently asked questions</h2>
          {faqs.map((faq, index) => (
            <article className="support-faq-card" key={`${index}-${faq.question}`}>
              <h3>{faq.question}</h3>
              <p>{faq.answer}</p>
            </article>
          ))}
        </section>
      )}
    </>
  );
}
