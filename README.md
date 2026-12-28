# TataPay App

TataPay is a TanStack Start web app backed by Supabase.

**Web app**: https://zesty-raindrop-bf40e8.netlify.app

## Development

You need Node.js and npm.

```sh
npm install
npm run dev
```

## Netlify deployment

Connect this repository to Netlify with the repository root as the base directory.
Use `npm run build` as the build command and `dist` as the publish directory.
Configure the Supabase URL and publishable key for both client and server use.
Keep `SUPABASE_SERVICE_ROLE_KEY` server-side only; never use a `VITE_` prefix.
Set `DATABASE_URL` to the Supabase Postgres connection string when running
Drizzle migrations.

## Android app download

The Expo Android app opens the hosted web app at the `tatapayUrl` in
`expo/app.json`. Update that URL and increment `android.versionCode` before
building a new APK; the app uses the URL embedded at build time. Set
`VITE_ANDROID_APK_URL` to the HTTPS URL of that APK so the website's download
button points to the latest release. Leave it unset until the new APK is ready;
do not point it at an older, unverified build. APKs are built with Expo/EAS.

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
in Netlify Functions. Do not use `VITE_` prefixes for these credentials. Until
both secrets are configured, the app reads settings directly from Supabase.

## AI features

AI-assisted sign-in help and announcement poster generation are disabled. The
sign-in help provides static instructions; existing saved announcement images
can still be displayed.

INR deposit orders allow up to three unpaid active orders per user. Cancelling
three INR orders within one hour blocks new INR orders for one hour after the
latest cancellation. USDT orders expire 15 minutes after creation; deploy the
Supabase migration before deploying the frontend.

## Supabase database

Database changes are in `drizzle/migrations` and `supabase/migrations`. For a
new, empty project, apply the Drizzle migrations first in numeric order, then
the Supabase migrations in timestamp order. Do not apply a fresh setup to an
already initialized database. These migrations create schema and defaults;
they do not restore user accounts or transaction data.

To configure the current INR offer on an existing TataPay database, run
`supabase/migrations/20261225160000_tatapay_inr_deposit_offers.sql` once in that
project's SQL Editor, then deploy the matching frontend. It sets INR/UPI
deposits to ₹300–₹25,000 with 6% cashback and separate first/second approved
deposit bonus tiers. USDT rates and limits are unchanged. Tier bonuses are
credited only by the server after payment verification and approval.
