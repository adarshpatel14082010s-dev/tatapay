import {
  ArrowDownToLine,
  ArrowRight,
  BadgeIndianRupee,
  Check,
  ShieldCheck,
  Smartphone,
  Sparkles,
  UsersRound,
  WalletCards,
} from "lucide-react";
import logo from "@/assets/tatapay-logo.png";
import rewardsWallet from "@/assets/rewards-wallet.png";
import { getAndroidApkDownloadUrl } from "@/lib/native-app";

const features = [
  {
    icon: WalletCards,
    title: "Easy deposits",
    description: "Add money to your wallet with a simple in-app flow.",
    color: "bg-emerald-100 text-emerald-700",
  },
  {
    icon: BadgeIndianRupee,
    title: "Quick withdrawals",
    description: "Request a withdrawal from your available wallet balance.",
    color: "bg-sky-100 text-sky-700",
  },
  {
    icon: UsersRound,
    title: "Refer & earn",
    description: "Invite friends and explore TataPay referral rewards.",
    color: "bg-amber-100 text-amber-700",
  },
];

const steps = [
  "Download the TataPay Android app",
  "Open the app and sign in or create your account",
  "Explore your wallet and available features",
];

export function AppOnlyGate() {
  const configuredApkUrl = import.meta.env["VITE_ANDROID_APK_URL"];
  const apkDownloadUrl = configuredApkUrl
    ? getAndroidApkDownloadUrl(configuredApkUrl)
    : "https://expo.dev/artifacts/eas/i6NP4H5Tv2H-3gUoB8vMZyPVch2GZM7md4zqikcbtcM.apk";

  return (
    <main className="min-h-screen overflow-hidden bg-[#f3f6fc] pb-24 text-[#142d58]">
      <header className="mx-auto flex h-[76px] max-w-6xl items-center justify-between px-5 sm:px-8">
        <a href="/" className="flex items-center gap-2.5" aria-label="TataPay">
          <img src={logo} alt="" width={40} height={40} className="rounded-xl object-contain" />
          <span className="text-[21px] font-extrabold tracking-tight">
            tatapay<span className="text-emerald-600">.</span>
          </span>
        </a>
        <a
          href="#download"
          className="inline-flex h-10 items-center gap-2 rounded-full bg-gradient-to-r from-[#ff9a35] to-[#f06d26] px-4 text-sm font-semibold text-white shadow-sm transition hover:brightness-105 sm:px-5"
        >
          <ArrowDownToLine size={16} aria-hidden="true" />
          <span className="hidden sm:inline">Download app</span>
          <span className="sm:hidden">Download</span>
        </a>
      </header>

      <div className="mx-auto max-w-6xl px-5 sm:px-8">
        <section className="relative mt-3 overflow-hidden rounded-[30px] bg-[radial-gradient(ellipse_at_50%_45%,#173b78_0%,#0b2050_52%,#071638_100%)] px-6 pb-10 pt-9 text-center text-white sm:px-10 sm:pb-12 sm:pt-12">
          <div className="absolute -right-20 -top-28 size-72 rounded-full bg-[#1f4b89]/25" />
          <div className="absolute -bottom-36 left-[15%] size-64 rounded-full bg-[#284d83]/25" />
          <div className="relative z-10 mx-auto max-w-2xl">
            <span className="inline-flex items-center gap-2 rounded-full border border-white/15 bg-white/[0.08] px-3 py-1.5 text-[11px] font-bold uppercase tracking-[0.16em] text-[#c2d5ff]">
              <Sparkles size={14} aria-hidden="true" />
              TataPay Android app
            </span>
            <h1 className="mt-5 text-[38px] font-extrabold uppercase leading-[1.08] tracking-[0.015em] sm:text-5xl">
              Your money
              <br />
              Your next step
            </h1>
            <p className="mx-auto mt-4 max-w-md text-sm leading-6 text-[#c5d2ec] sm:text-base">
              A simpler way to manage your TataPay wallet. Download the app to sign in and get
              started.
            </p>
            <img
              src={rewardsWallet}
              alt=""
              aria-hidden="true"
              className="relative z-10 mx-auto mt-1 w-[230px] sm:w-[290px] lg:w-[320px]"
            />
            <a
              id="download"
              href={apkDownloadUrl ?? undefined}
              aria-disabled={!apkDownloadUrl}
              className={`mt-7 inline-flex min-h-12 items-center justify-center gap-2.5 rounded-full px-6 py-3 text-sm font-bold shadow-sm transition-all ${
                apkDownloadUrl
                  ? "bg-gradient-to-r from-[#ff9a35] to-[#f06d26] text-white hover:-translate-y-0.5 hover:brightness-105"
                  : "cursor-not-allowed bg-[#f18435]/60 text-white/90"
              }`}
              onClick={(event) => {
                if (!apkDownloadUrl) event.preventDefault();
              }}
            >
              <ArrowDownToLine size={18} aria-hidden="true" />
              {apkDownloadUrl ? "Download TataPay APK" : "APK download coming soon"}
            </a>
            <p className="mt-3 text-xs text-[#b8c8e5]">
              Android app required for sign-in and account features.
            </p>
          </div>
          <div className="absolute right-8 top-8 hidden size-12 items-center justify-center rounded-2xl bg-white/10 text-[#ffc078] sm:flex lg:right-14 lg:top-12">
            <Smartphone size={22} aria-hidden="true" />
          </div>
        </section>

        <section className="py-12 sm:py-16">
          <div className="mb-6 flex items-end justify-between gap-4">
            <div>
              <p className="text-xs font-bold uppercase tracking-[0.16em] text-[#ef762b]">
                Made for everyday money
              </p>
              <h2 className="mt-2 text-2xl font-bold tracking-tight sm:text-3xl">
                Your wallet, made simpler
              </h2>
            </div>
            <span className="mb-1 hidden text-sm text-[#73877f] sm:inline">All in the app</span>
          </div>
          <div className="grid gap-4 rounded-[26px] bg-[#e8eef9] p-4 sm:grid-cols-3 sm:p-5">
            {features.map(({ icon: Icon, title, description, color }) => (
              <article
                key={title}
                className="rounded-2xl border border-white/10 bg-gradient-to-br from-[#183b75] to-[#102b5d] p-5 text-white shadow-[0_8px_28px_rgba(20,45,88,0.12)] sm:p-6"
              >
                <div className={`grid size-11 place-items-center rounded-[14px] ${color}`}>
                  <Icon size={21} aria-hidden="true" />
                </div>
                <h3 className="mt-5 text-base font-bold">{title}</h3>
                <p className="mt-2 text-sm leading-6 text-[#c3d0e7]">{description}</p>
              </article>
            ))}
          </div>
        </section>

        <section className="grid gap-5 rounded-[28px] bg-gradient-to-br from-[#102b5b] to-[#081a3b] p-6 text-white sm:p-9 lg:grid-cols-[0.9fr_1.1fr] lg:items-center lg:p-11">
          <div>
            <div className="grid size-11 place-items-center rounded-2xl bg-white/10 text-[#ffba72]">
              <ShieldCheck size={23} aria-hidden="true" />
            </div>
            <h2 className="mt-5 max-w-sm text-2xl font-bold leading-tight sm:text-3xl">
              Why choose TataPay?
            </h2>
            <p className="mt-3 max-w-sm text-sm leading-6 text-[#c3d0e7]">
              Your TataPay account and wallet features are available in one easy-to-use app.
            </p>
          </div>
          <ul className="grid gap-3">
            {[
              "Sign in to your account in the app",
              "View your wallet and activity",
              "Find deposits, withdrawals and support",
            ].map((item) => (
              <li
                key={item}
                className="flex items-center gap-3 rounded-xl border border-white/10 bg-white/[0.06] px-4 py-3.5 text-sm"
              >
                <span className="grid size-6 shrink-0 place-items-center rounded-full bg-[#ffae65]/15 text-[#ffba72]">
                  <Check size={14} strokeWidth={3} aria-hidden="true" />
                </span>
                {item}
              </li>
            ))}
          </ul>
        </section>

        <section className="my-12 grid gap-6 rounded-[26px] border border-[#e2e8f1] bg-white p-6 shadow-[0_8px_28px_rgba(20,45,88,0.06)] sm:my-16 sm:grid-cols-[1fr_auto] sm:items-center sm:p-9">
          <div>
            <p className="text-xs font-bold uppercase tracking-[0.16em] text-[#ef762b]">
              Get started
            </p>
            <h2 className="mt-2 text-2xl font-bold tracking-tight">Three steps to TataPay</h2>
            <ol className="mt-5 grid gap-3">
              {steps.map((step, index) => (
                <li key={step} className="flex items-center gap-3 text-sm text-[#60718a]">
                  <span className="grid size-7 shrink-0 place-items-center rounded-full bg-[#fff0df] text-xs font-bold text-[#df6825]">
                    {index + 1}
                  </span>
                  {step}
                </li>
              ))}
            </ol>
          </div>
          <a
            href="#download"
            className="inline-flex min-h-11 items-center justify-center gap-2 rounded-full border border-[#dde5f1] px-5 text-sm font-bold text-[#21416e] transition-colors hover:bg-[#f2f5fb]"
          >
            Get the app <ArrowRight size={16} aria-hidden="true" />
          </a>
        </section>

        <footer className="border-t border-[#e0e7f0] py-6 text-center text-xs text-[#8190a4]">
          <span>© {new Date().getFullYear()} TataPay</span>
          <span className="mx-2">·</span>
          <span>Download the app to continue</span>
        </footer>
      </div>

      <div className="fixed inset-x-0 bottom-0 z-20 border-t border-[#e1e7ef] bg-white/95 p-3 shadow-[0_-8px_25px_rgba(20,45,88,0.08)] backdrop-blur sm:hidden">
        <a
          href={apkDownloadUrl ?? undefined}
          aria-disabled={!apkDownloadUrl}
          className={`mx-auto flex min-h-12 max-w-lg items-center justify-center gap-2 rounded-full px-5 text-sm font-bold text-white ${
            apkDownloadUrl
              ? "bg-gradient-to-r from-[#ff9a35] to-[#f06d26] active:brightness-105"
              : "bg-[#f18435]/65"
          }`}
          onClick={(event) => {
            if (!apkDownloadUrl) event.preventDefault();
          }}
        >
          <ArrowDownToLine size={18} aria-hidden="true" />
          {apkDownloadUrl ? "Download TataPay APK" : "APK download coming soon"}
        </a>
      </div>
    </main>
  );
}
