# TataPay App

this type of interfqace

This project was built with [Lovable](https://lovable.dev).

**Live app**: Configure the TataPay Lovable deployment URL after publishing.

## Build with Lovable

Continue developing this project in the [Lovable editor](https://lovable.dev/projects/25670b0e-c6b6-4972-8b3f-277bef8bc60e).

- **Ship faster**: describe what you want to build and Lovable handles the code.
- **Stay in sync**: every change made in Lovable is committed straight to this repository.
- **Full ownership**: this code is yours. Push to `main` on GitHub and your changes sync back into Lovable, ready for your next prompt.

## Development

Prefer working locally? You need Node.js and npm — [install with nvm](https://github.com/nvm-sh/nvm#installing-and-updating).

```sh
git clone <this-repository-url>
cd <repository-name>
npm i
npm run dev
```

## Android app download

The website shows an APK-required screen outside the Android app and links to
the current TataPay APK hosted by Expo. Set `VITE_ANDROID_APK_URL` to override
the download URL for a later APK release.

## USDT deposit settings

The USDT limits, INR conversion rate, and bonus rate are stored in the
`public.usdt_deposit_settings` database row. The USDT screen and the
`create_usdt_order` RPC both read that row, so deploy the database migration
before deploying the frontend:

```sh
supabase link
supabase db push
```

The equivalent Drizzle migration is in `drizzle/migrations`; use
`npx drizzle-kit migrate` when deploying through the configured Drizzle
connection instead.

## Public settings cache

Public app settings are cached in Upstash Redis for 30 seconds. Wallet,
transaction, and other user-specific financial records are never cached in
Redis. To enable the cache, create an Upstash Redis database and set
`UPSTASH_REDIS_REST_URL` and `UPSTASH_REDIS_REST_TOKEN` as server-side secrets
in the TataPay Lovable Cloud project. Do not use `VITE_` prefixes for these
credentials. Until both secrets are configured, the app reads settings
directly from Supabase.

## AI announcement posters

Run `supabase/migrations/20261225160000_tatapay_inr_deposit_offers.sql` first
if it has not already been applied, then run
`supabase/migrations/20261225231300_tatapay_ai_announcement_posters.sql` once
in the TataPay Supabase project before using poster generation. Poster
generation runs through the Lovable AI Gateway with the project's managed
`LOVABLE_API_KEY`; no separate Gemini key is needed. Admins can generate a
poster from the announcement title and message in **Admin → Platform settings**.
Each explicit generation sends the announcement text to Gemini and uses
workspace AI credits. Save platform settings to publish the poster; the popup shows the saved
image and exact message once per app session.

INR deposit orders allow up to three unpaid active orders per user. Cancelling
three INR orders within one hour blocks new INR orders for one hour after the
latest cancellation. USDT orders expire 15 minutes after creation; deploy the
Supabase migration before deploying the frontend.

## Lovable SQL Editor

For a new, empty TataPay database, run `TATAPAY_DATABASE_SETUP.sql` once.
For an existing database whose app settings RPC returns invalid settings, run
`TATAPAY_SETTINGS_FIX.sql` to add the first-deposit bonus tier expected by the
app. Do not run the full setup script on an already initialized database.

To configure the current INR offer on an existing TataPay database, run
`supabase/migrations/20261225160000_tatapay_inr_deposit_offers.sql` once in that
project's SQL Editor, then publish the matching frontend. It sets INR/UPI
deposits to ₹300–₹25,000 with 6% cashback and separate first/second approved
deposit bonus tiers. USDT rates and limits are unchanged. Tier bonuses are
credited only by the server after payment verification and approval.
