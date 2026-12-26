<!-- LOVABLE:BEGIN -->
> [!IMPORTANT]
> This project is connected to [Lovable](https://lovable.dev). Avoid rewriting
> published git history — force pushing, or rebasing/amending/squashing commits
> that are already pushed — as it rewrites history on Lovable's side and the
> user will likely lose their project history.
>
> Commits you push to the connected branch sync back to Lovable and show up in
> the editor, so keep the branch in a working state.
<!-- LOVABLE:END -->

## App architecture
- Android APK exports wrap the published HTTPS TataPay site with a same-origin WebView and system image picker; retain signing material only in private Files metadata so future APK updates keep the same identity.
- Use the shared wallet calculation and owner-scoped wallet hook on financial screens; approved withdrawals debit the posted balance, while pending withdrawals reserve spendable funds to prevent double spending.
- Keep screenshot-based financial views in shared fintech modules and top-level TanStack routes so navigation remains shareable and consistent.
- This interface uses unconnected zero-balance views; never simulate persisted transactions or approval without an authenticated financial ledger.
- Use the shared shell for header, navigation, and support across all financial pages to preserve a consistent mobile experience.
- Keep consumer withdrawal screens in shared fintech modules and submit payout requests through the balance-checking RPC so fund reservations remain server-enforced.
- Keep the unconnected admin preview at /admin in its own workspace without the consumer bottom navigation; do not expose live financial records or mutations until server-enforced administrator access is connected.
- Import the Cloud client from `src/lib/db.ts` (server: `src/lib/db.server.ts`) and table types from `src/lib/database-schema.ts`, not the generated integration files, so screens stay type-checked while the Cloud database lacks the tables.
- Make AI model calls on the server through `@lovable.dev/ai-gateway` with the managed project key, not provider keys or direct provider URLs, so usage is billed and logged in one place.
