import { useEffect, useState } from "react";
import { Check, Plus, Save, Trash2 } from "lucide-react";
import { Button } from "@/components/ui/button";
import { supabase } from "@/lib/db";
import {
  defaultPlatformSettings,
  platformSettingsSchema,
  type PlatformSettings,
} from "@/lib/platform-settings";

const localDateTime = (value: string | null | undefined) => {
  if (!value) return "";
  const date = new Date(value);
  return Number.isNaN(date.getTime())
    ? ""
    : new Date(date.getTime() - date.getTimezoneOffset() * 60000).toISOString().slice(0, 16);
};

export function AdminSettings() {
  const [settings, setSettings] = useState<PlatformSettings>(defaultPlatformSettings);
  const [loading, setLoading] = useState(true);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const [saved, setSaved] = useState("");
  const [posterPreviewFailed, setPosterPreviewFailed] = useState(false);
  const [savedPosterPath, setSavedPosterPath] = useState<string | null>(null);
  const [audit, setAudit] = useState<{ id: number; action: string; created_at: string }[]>([]);

  async function load() {
    setLoading(true);
    setError("");
    const [{ data, error: settingsError }, { data: auditRows, error: auditError }] =
      await Promise.all([
        supabase.rpc("get_admin_app_settings"),
        supabase.rpc("get_admin_audit_log"),
      ]);
    if (settingsError) {
      setError(settingsError.message);
      setLoading(false);
      return;
    }
    const parsed = platformSettingsSchema.safeParse(data);
    if (!parsed.success) {
      setError("The server returned invalid platform settings.");
      setLoading(false);
      return;
    }
    if (auditError) {
      console.error("Could not load admin settings audit log.", auditError);
      setError("Settings loaded, but the audit log could not be loaded.");
    }
    setSettings(parsed.data);
    setSavedPosterPath(parsed.data.announcement_image_path ?? null);
    setAudit(
      (auditRows ?? []).map((row) => ({
        id: row.id,
        action: row.action,
        created_at: row.created_at,
      })),
    );
    setLoading(false);
  }

  useEffect(() => {
    void load();
  }, []);

  function update<K extends keyof PlatformSettings>(key: K, value: PlatformSettings[K]) {
    setSettings((current) => {
      const next = { ...current, [key]: value };
      if (
        (key === "announcement_title" || key === "announcement_body") &&
        current.announcement_image_path
      ) {
        next.announcement_image_path = null;
      }
      return next;
    });
    setSaved("");
  }

  async function save(event: React.FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setBusy(true);
    setError("");
    setSaved("");
    const {
      referral_active: _referralActive,
      updated_at: _updatedAt,
      announcement_image_path: posterPath,
      ...payload
    } = settings;
    const { error: saveError } = await supabase.rpc("update_admin_app_settings", {
      _settings: {
        ...payload,
        referral_starts_at: settings.referral_starts_at || "",
        referral_ends_at: settings.referral_ends_at || "",
      },
    });
    if (saveError) {
      setBusy(false);
      setError(saveError.message);
      return;
    }
    const normalizedPosterPath = posterPath ?? null;
    if (normalizedPosterPath !== savedPosterPath) {
      const { error: posterSaveError } = await supabase.rpc("update_admin_announcement_image", {
        _image_path: normalizedPosterPath,
      });
      if (posterSaveError) {
        setBusy(false);
        setError(
          `Settings were saved, but the announcement poster was not: ${posterSaveError.message}`,
        );
        await load();
        return;
      }
      setSavedPosterPath(normalizedPosterPath);
    }
    setBusy(false);
    try {
      window.localStorage.removeItem("tatapay.usdt-rate.v1");
    } catch {
      // The server setting is already saved; the existing cache expires on refresh.
    }
    setSaved("Settings saved. Changes are enforced by the server.");
    await load();
  }

  const posterPreviewUrl = settings.announcement_image_path
    ? supabase.storage.from("announcement-posters").getPublicUrl(settings.announcement_image_path)
        .data.publicUrl
    : null;

  useEffect(() => {
    setPosterPreviewFailed(false);
  }, [posterPreviewUrl]);

  const input = "form-input";
  if (loading) return <p className="text-sm text-muted-foreground">Loading secure settings…</p>;

  return (
    <div className="space-y-5">
      {error && (
        <p className="text-sm text-destructive" role="alert">
          {error}
        </p>
      )}
      <form className="space-y-5" onSubmit={save}>
        <section className="rounded-xl border bg-card p-4">
          <h2 className="mb-4 font-semibold">Deposits</h2>
          <label className="mb-4 flex items-center gap-2 text-sm">
            <input
              type="checkbox"
              checked={settings.inr_deposits_enabled}
              onChange={(event) => update("inr_deposits_enabled", event.target.checked)}
            />{" "}
            Enable INR deposits
          </label>
          <div className="grid gap-3 sm:grid-cols-2">
            <label className="field-label">
              INR minimum
              <input
                className={input}
                type="number"
                min="1"
                step="1"
                value={settings.inr_min_deposit}
                onChange={(event) => update("inr_min_deposit", Number(event.target.value))}
              />
            </label>
            <label className="field-label">
              INR maximum
              <input
                className={input}
                type="number"
                min="1"
                step="1"
                value={settings.inr_max_deposit}
                onChange={(event) => update("inr_max_deposit", Number(event.target.value))}
              />
            </label>
          </div>
          <label className="mt-4 flex items-center gap-2 text-sm">
            <input
              type="checkbox"
              checked={settings.usdt_deposits_enabled}
              onChange={(event) => update("usdt_deposits_enabled", event.target.checked)}
            />{" "}
            Enable USDT deposits
          </label>
          <div className="mt-3 grid gap-3 sm:grid-cols-2">
            <label className="field-label">
              USDT minimum
              <input
                className={input}
                type="number"
                min="1"
                step="1"
                value={settings.usdt_min_deposit}
                onChange={(event) => update("usdt_min_deposit", Number(event.target.value))}
              />
            </label>
            <label className="field-label">
              USDT maximum
              <input
                className={input}
                type="number"
                min="1"
                step="1"
                value={settings.usdt_max_deposit}
                onChange={(event) => update("usdt_max_deposit", Number(event.target.value))}
              />
            </label>
            <label className="field-label">
              INR per USDT
              <input
                className={input}
                type="number"
                min="0.01"
                step="0.01"
                value={settings.inr_per_usdt}
                onChange={(event) => update("inr_per_usdt", Number(event.target.value))}
              />
            </label>
            <label className="field-label">
              INR cashback percent
              <input
                className={input}
                type="number"
                min="0"
                max="99.99"
                step="0.01"
                value={settings.inr_bonus_rate * 100}
                onChange={(event) => update("inr_bonus_rate", Number(event.target.value) / 100)}
              />
            </label>
            <label className="field-label">
              USDT bonus percent
              <input
                className={input}
                type="number"
                min="0"
                max="99.99"
                step="0.01"
                value={settings.bonus_rate * 100}
                onChange={(event) => update("bonus_rate", Number(event.target.value) / 100)}
              />
            </label>
            <label className="field-label">
              USDT TRC20 receiving address
              <input
                className={input}
                maxLength={128}
                value={settings.usdt_trc20_address}
                onChange={(event) => update("usdt_trc20_address", event.target.value.trim())}
              />
            </label>
            <label className="field-label">
              USDT BSC (BEP20) receiving address
              <input
                className={input}
                maxLength={128}
                value={settings.usdt_bsc20_address}
                onChange={(event) => update("usdt_bsc20_address", event.target.value.trim())}
              />
            </label>
            <div className="sm:col-span-2">
              <div className="mb-2 flex items-center justify-between gap-2">
                <span className="field-label">First deposit bonus thresholds</span>
                <Button
                  type="button"
                  size="sm"
                  variant="outline"
                  disabled={
                    settings.first_deposit_bonus_tiers.length >= 20 ||
                    Math.max(...settings.first_deposit_bonus_tiers.map((tier) => tier.minimum)) >
                      9_999_500
                  }
                  onClick={() => {
                    const minimum =
                      Math.max(...settings.first_deposit_bonus_tiers.map((tier) => tier.minimum)) +
                      500;
                    update("first_deposit_bonus_tiers", [
                      ...settings.first_deposit_bonus_tiers,
                      { minimum, bonus: 0 },
                    ]);
                  }}
                >
                  <Plus size={16} /> Add threshold
                </Button>
              </div>
              <p className="mb-3 text-xs text-muted-foreground">
                For a user's first approved deposit, the highest threshold they meet determines the
                bonus.
              </p>
              <div className="space-y-2">
                {settings.first_deposit_bonus_tiers.map((tier, index) => (
                  <div className="grid gap-2 sm:grid-cols-[1fr_1fr_auto]" key={index}>
                    <label className="field-label">
                      Threshold (₹)
                      <input
                        className={input}
                        type="number"
                        min="1"
                        max="10000000"
                        step="1"
                        value={tier.minimum}
                        onChange={(event) =>
                          update(
                            "first_deposit_bonus_tiers",
                            settings.first_deposit_bonus_tiers.map((item, i) =>
                              i === index ? { ...item, minimum: Number(event.target.value) } : item,
                            ),
                          )
                        }
                      />
                    </label>
                    <label className="field-label">
                      Bonus (₹)
                      <input
                        className={input}
                        type="number"
                        min="0"
                        max="10000000"
                        step="0.01"
                        value={tier.bonus}
                        onChange={(event) =>
                          update(
                            "first_deposit_bonus_tiers",
                            settings.first_deposit_bonus_tiers.map((item, i) =>
                              i === index ? { ...item, bonus: Number(event.target.value) } : item,
                            ),
                          )
                        }
                      />
                    </label>
                    <Button
                      type="button"
                      size="icon"
                      variant="ghost"
                      aria-label={`Remove first deposit threshold ${index + 1}`}
                      disabled={settings.first_deposit_bonus_tiers.length === 1}
                      onClick={() =>
                        update(
                          "first_deposit_bonus_tiers",
                          settings.first_deposit_bonus_tiers.filter((_, i) => i !== index),
                        )
                      }
                    >
                      <Trash2 size={16} />
                    </Button>
                  </div>
                ))}
              </div>
            </div>
            <div className="sm:col-span-2">
              <div className="mb-2 flex items-center justify-between gap-2">
                <span className="field-label">Second approved INR deposit bonus thresholds</span>
                <Button
                  type="button"
                  size="sm"
                  variant="outline"
                  disabled={
                    settings.second_deposit_bonus_tiers.length >= 20 ||
                    Math.max(...settings.second_deposit_bonus_tiers.map((tier) => tier.minimum)) >
                      9_999_500
                  }
                  onClick={() => {
                    const minimum =
                      Math.max(...settings.second_deposit_bonus_tiers.map((tier) => tier.minimum)) +
                      500;
                    update("second_deposit_bonus_tiers", [
                      ...settings.second_deposit_bonus_tiers,
                      { minimum, bonus: 0 },
                    ]);
                  }}
                >
                  <Plus size={16} /> Add threshold
                </Button>
              </div>
              <div className="mt-2 space-y-2">
                {settings.second_deposit_bonus_tiers.map((tier, index) => (
                  <div className="grid gap-2 sm:grid-cols-[1fr_1fr_auto]" key={index}>
                    <label className="field-label">
                      Threshold (₹)
                      <input
                        className={input}
                        type="number"
                        min="1"
                        max="10000000"
                        step="1"
                        value={tier.minimum}
                        onChange={(event) =>
                          update(
                            "second_deposit_bonus_tiers",
                            settings.second_deposit_bonus_tiers.map((item, i) =>
                              i === index ? { ...item, minimum: Number(event.target.value) } : item,
                            ),
                          )
                        }
                      />
                    </label>
                    <label className="field-label">
                      Bonus (₹)
                      <input
                        className={input}
                        type="number"
                        min="0"
                        max="10000000"
                        step="0.01"
                        value={tier.bonus}
                        onChange={(event) =>
                          update(
                            "second_deposit_bonus_tiers",
                            settings.second_deposit_bonus_tiers.map((item, i) =>
                              i === index ? { ...item, bonus: Number(event.target.value) } : item,
                            ),
                          )
                        }
                      />
                    </label>
                    <Button
                      type="button"
                      size="icon"
                      variant="ghost"
                      aria-label={`Remove second deposit threshold ${index + 1}`}
                      disabled={settings.second_deposit_bonus_tiers.length === 1}
                      onClick={() =>
                        update(
                          "second_deposit_bonus_tiers",
                          settings.second_deposit_bonus_tiers.filter((_, i) => i !== index),
                        )
                      }
                    >
                      <Trash2 size={16} />
                    </Button>
                  </div>
                ))}
              </div>
              <p className="mt-2 text-xs text-muted-foreground">
                The highest threshold reached applies to the user's second approved INR deposit.
                USDT deposits do not count toward these tiers.
              </p>
            </div>
          </div>
        </section>

        <section className="rounded-xl border bg-card p-4">
          <h2 className="mb-4 font-semibold">Withdrawals</h2>
          <label className="mb-4 flex items-center gap-2 text-sm">
            <input
              type="checkbox"
              checked={settings.withdrawals_enabled}
              onChange={(event) => update("withdrawals_enabled", event.target.checked)}
            />{" "}
            Enable withdrawals
          </label>
          <label className="field-label">
            Minimum withdrawal amount
            <input
              className={input}
              type="number"
              min="1"
              step="1"
              value={settings.min_withdrawal}
              onChange={(event) => update("min_withdrawal", Number(event.target.value))}
            />
          </label>
          <p className="mt-3 text-xs text-muted-foreground">
            Users submit UPI or bank payout details. A request reserves the full available balance;
            admins choose a payout amount up to that reserved amount and approve only after paying.
          </p>
        </section>

        <section className="rounded-xl border bg-card p-4">
          <h2 className="mb-4 font-semibold">Referral campaign</h2>
          <label className="mb-4 flex items-center gap-2 text-sm">
            <input
              type="checkbox"
              checked={settings.referral_enabled}
              onChange={(event) => update("referral_enabled", event.target.checked)}
            />{" "}
            Enable referral campaign
          </label>
          <p className="text-sm text-muted-foreground">
            The referrer gets ₹50 total on the invited user's first approved deposit. Each later
            approved deposit earns 1%.
          </p>
          <div className="mt-3 grid gap-3 sm:grid-cols-2">
            <label className="field-label">
              Starts at (optional)
              <input
                className={input}
                type="datetime-local"
                value={localDateTime(settings.referral_starts_at)}
                onChange={(event) =>
                  update(
                    "referral_starts_at",
                    event.target.value ? new Date(event.target.value).toISOString() : null,
                  )
                }
              />
            </label>
            <label className="field-label">
              Ends at (optional)
              <input
                className={input}
                type="datetime-local"
                value={localDateTime(settings.referral_ends_at)}
                onChange={(event) =>
                  update(
                    "referral_ends_at",
                    event.target.value ? new Date(event.target.value).toISOString() : null,
                  )
                }
              />
            </label>
          </div>
          <p className="mt-2 text-xs text-muted-foreground">
            The first-deposit reward is ₹50 total, not ₹50 plus 1%. Later deposits earn 1% after
            approval.
          </p>
        </section>

        <section className="rounded-xl border bg-card p-4">
          <h2 className="mb-4 font-semibold">Announcement and support</h2>
          <label className="mb-3 flex items-center gap-2 text-sm">
            <input
              type="checkbox"
              checked={settings.announcement_active}
              onChange={(event) => update("announcement_active", event.target.checked)}
            />{" "}
            Show customer announcement
          </label>
          <label className="field-label">
            Announcement title
            <input
              className={input}
              maxLength={120}
              value={settings.announcement_title}
              onChange={(event) => update("announcement_title", event.target.value)}
            />
          </label>
          <label className="field-label mt-3">
            Announcement message
            <textarea
              className={input}
              maxLength={2000}
              rows={3}
              value={settings.announcement_body}
              onChange={(event) => update("announcement_body", event.target.value)}
            />
          </label>
          <div className="mt-4 space-y-3 rounded-lg border p-3">
            <p className="text-xs text-muted-foreground">
              Poster generation is unavailable. Existing saved posters remain visible; announcements
              can still be published as text.
            </p>
            {posterPreviewUrl && !posterPreviewFailed && (
              <img
                src={posterPreviewUrl}
                alt="Generated announcement poster preview"
                className="mx-auto max-h-80 w-full rounded-lg border object-contain"
                onError={() => setPosterPreviewFailed(true)}
              />
            )}
            {posterPreviewUrl && posterPreviewFailed && (
              <p className="text-sm text-destructive" role="alert">
                The poster file could not be loaded. Check the announcement-posters storage bucket
                and migration.
              </p>
            )}
            {settings.announcement_image_path !== savedPosterPath &&
              settings.announcement_image_path && (
                <p className="text-xs text-muted-foreground">
                  Poster preview is not published yet. Save platform settings to publish it.
                </p>
              )}
          </div>
          <label className="field-label mt-3">
            Support contact or instructions
            <textarea
              className={input}
              maxLength={200}
              rows={2}
              value={settings.support_contact}
              onChange={(event) => update("support_contact", event.target.value)}
            />
          </label>
        </section>

        <section className="rounded-xl border bg-card p-4">
          <div className="mb-4 flex items-center justify-between gap-2">
            <h2 className="font-semibold">Frequently asked questions</h2>
            <Button
              type="button"
              size="sm"
              variant="outline"
              onClick={() => update("faqs", [...settings.faqs, { question: "", answer: "" }])}
            >
              <Plus size={16} /> Add FAQ
            </Button>
          </div>
          {settings.faqs.map((faq, index) => (
            <div
              className="mb-3 grid gap-2 rounded-lg border p-3 sm:grid-cols-[1fr_1fr_auto]"
              key={index}
            >
              <input
                className={input}
                maxLength={200}
                aria-label={`Question ${index + 1}`}
                placeholder="Question"
                value={faq.question}
                onChange={(event) =>
                  update(
                    "faqs",
                    settings.faqs.map((item, i) =>
                      i === index ? { ...item, question: event.target.value } : item,
                    ),
                  )
                }
              />
              <textarea
                className={input}
                maxLength={1000}
                aria-label={`Answer ${index + 1}`}
                placeholder="Answer"
                value={faq.answer}
                onChange={(event) =>
                  update(
                    "faqs",
                    settings.faqs.map((item, i) =>
                      i === index ? { ...item, answer: event.target.value } : item,
                    ),
                  )
                }
              />
              <Button
                type="button"
                size="icon"
                variant="ghost"
                aria-label={`Remove question ${index + 1}`}
                onClick={() =>
                  update(
                    "faqs",
                    settings.faqs.filter((_, i) => i !== index),
                  )
                }
              >
                <Trash2 size={16} />
              </Button>
            </div>
          ))}
          {settings.faqs.length === 0 && (
            <p className="text-sm text-muted-foreground">No FAQ entries yet.</p>
          )}
        </section>

        {error && (
          <p className="text-sm text-destructive" role="alert">
            {error}
          </p>
        )}
        {saved && (
          <p className="text-sm text-primary" role="status">
            {saved}
          </p>
        )}
        <Button type="submit" disabled={busy} className="w-full">
          {busy ? (
            "Saving…"
          ) : (
            <>
              <Save size={16} /> Save platform settings <Check size={16} />
            </>
          )}
        </Button>
      </form>

      <section className="rounded-xl border bg-card p-4">
        <h2 className="mb-3 font-semibold">Recent settings changes</h2>
        {audit.length === 0 ? (
          <p className="text-sm text-muted-foreground">No settings changes recorded yet.</p>
        ) : (
          <ul className="space-y-2">
            {audit.map((item) => (
              <li key={item.id} className="flex justify-between gap-3 border-b pb-2 text-sm">
                <span>{item.action.replaceAll("_", " ")}</span>
                <time className="text-xs text-muted-foreground">
                  {new Date(item.created_at).toLocaleString("en-IN")}
                </time>
              </li>
            ))}
          </ul>
        )}
      </section>
    </div>
  );
}
