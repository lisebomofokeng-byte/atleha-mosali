# Atleha Mosali

Procurement-ready tender and RFQ management platform designed to help South African women-owned businesses analyse opportunities, manage compliance, prepare bids and calculate accurate pricing, all from one workspace.

*Turning opportunities into contracts.*

## What's in this repo

| Path | What it is |
|---|---|
| `index.html` | The whole mobile app in one file (HTML, CSS, JavaScript). Open it in a browser or host it as a static site. |
| `supabase/migrations/` | Database tables, row-level security, the private `documents` storage bucket and per-user workspaces. |
| `supabase/seed.sql` | Fictional sample tenders so the list isn't empty before the live feed runs. |
| `supabase/functions/mosadi` | Mosadi, the AI tender consultant. Calls Claude with the API key kept on the server. |
| `supabase/functions/translate` | Google Translate for the 11 spoken official languages, key kept on the server. |
| `supabase/functions/tender-feed` | Imports live tenders from National Treasury's eTenders open data (OCDS) on a schedule. |
| `supabase/functions/account-delete` | POPIA right to deletion: removes the user's files and account. |

## Features

- Sign-up and sign-in with email (Supabase Auth), face recognition on supported phones, and a sample account for demos.
- Home with the active bid, closing time in SAST and the next task; tender search with filters; tender detail and bid/no-bid score.
- Bid workspace: requirements with plain-language explanations and RFQ page references, documents, pricing in rand, funding, review and submission.
- **Mosadi**, the tender consultant: type or talk, answers with document references and a next step, does admin (tasks, reminders, drafts). Reads answers aloud in a South African woman's voice where the phone has one.
- 12 official languages: voice input and Google Translate (South African Sign Language users type).
- Compliance vault with uploads to private storage.
- Low-data mode, offline checklists, community help points, shared-device sessions, and a WhatsApp preview of Mosadi.
- Privacy and security screen in POPIA terms: what's stored, where, consent switches, download and delete.

## Security

- **On the phone:** everything the app saves is encrypted with AES-256-GCM. The key is created on the device as a non-extractable Web Crypto key. On shared devices the key lives only in memory.
- **In transit:** HTTPS to Supabase, Claude and Google.
- **On the server:** Supabase encrypts data at rest. Every table has row-level security so a user can only read her own workspace, documents and profile. API keys for Claude and Google live in Supabase secrets, never in the app.
- **Deletion:** "Delete everything" calls `account-delete`, which removes stored files and the auth user. All rows cascade. The on-device key is destroyed too.
- **Limits:** `mosadi` and `translate` enforce a per-user hourly limit (`ai_usage` table).

## Your project

The app is already connected to the Supabase project **atleha-mosali** (`xwgzrpkjjnawilhtqjjm`, region eu-west-1):
- the database, sample tenders and storage bucket are created and security-checked (advisor: no issues);
- the four Edge Functions are deployed;
- `index.html` has the Project URL and publishable key built in.

Still to do in the dashboard: add the secrets (step 3), the email code (step 5) and the tender schedule (step 6).

## Set up Supabase from scratch (about 20 minutes)

You need a free [Supabase](https://supabase.com) account and the [Supabase CLI](https://supabase.com/docs/guides/cli).

1. **Create a project** in the Supabase dashboard. Choose the region closest to South Africa and note the database password.

2. **Link and push the database** from this folder:
   ```bash
   supabase login
   supabase link --project-ref YOUR_PROJECT_REF
   supabase db push --include-seed   # runs supabase/migrations, then the sample tenders in seed.sql
   ```

3. **Add secrets** (Project Settings → Edge Functions → Secrets, or the CLI):
   ```bash
   supabase secrets set ANTHROPIC_API_KEY=sk-ant-...           # Mosadi
   supabase secrets set GOOGLE_TRANSLATE_API_KEY=AIza...       # translation (enable Cloud Translation API)
   supabase secrets set CRON_SECRET=$(openssl rand -hex 24)    # protects tender-feed
   supabase secrets set APP_ORIGIN=https://your-app-address    # restricts browser calls to your site
   ```
   Optional: `ANTHROPIC_MODEL`, `ANTHROPIC_MODEL_QUICK`, `MOSADI_PER_HOUR` (default 60), `TRANSLATE_PER_HOUR` (default 300).

4. **Deploy the functions:**
   ```bash
   supabase functions deploy mosadi
   supabase functions deploy translate
   supabase functions deploy account-delete
   supabase functions deploy tender-feed --no-verify-jwt
   ```

5. **Email sign-up codes:** in Authentication → Email Templates → *Confirm signup*, add `{{ .Token }}` to the message so users get a 6-digit code (the app asks for it). Set Authentication → URL Configuration → Site URL to your app address.

6. **Schedule live tenders:** in the SQL editor, enable `pg_cron` and `pg_net`, then run (replace the values):
   ```sql
   select cron.schedule('tender-feed', '0 */3 * * *', $$
     select net.http_post(
       url := 'https://YOUR_PROJECT_REF.supabase.co/functions/v1/tender-feed',
       headers := jsonb_build_object('content-type','application/json','x-cron-secret','YOUR_CRON_SECRET'),
       body := '{"days":2}'::jsonb)
   $$);
   ```
   Check the first import in Table Editor → `tender_listings` and adjust `mapRelease` in `tender-feed` if a field comes through empty.

## Connect the app

Either:
- open the app, tap **Connect to your server** on the sign-in screen, and paste the **Project URL** and **anon public key** (Project Settings → API); or
- set them once in `index.html` (search for `SB_DEFAULT`) before hosting:
  ```js
  const SB_DEFAULT={url:'https://YOUR_PROJECT_REF.supabase.co',anonKey:'YOUR_ANON_KEY'};
  ```

Never put the **service-role** key in the app. The app refuses it.

## Host it

`index.html` is a static file. Any static host works: Netlify (drag and drop), Vercel, Cloudflare Pages or GitHub Pages (Settings → Pages → deploy from `main`). It must be served over HTTPS for encryption, the microphone and face recognition to work. Add the address to `APP_ORIGIN` and to Supabase's Site URL.

On iPhone, open the site in Safari, tap Share → **Add to Home Screen** to install it full-screen.

## Without Supabase

The app still runs on its own: sample data, on-device encrypted storage, and scripted answers from Mosadi. Inside Claude's artifact viewer, Mosadi uses Claude directly.

## Testing

The app was tested end to end against a local Supabase stack (Postgres 16, GoTrue, PostgREST and the Edge Functions on Deno) with stand-ins for Claude and Google:
- sign-up, profile, and workspace sync to a second device;
- live tenders from the database;
- Mosadi's answers and tool use through `mosadi`, usage logging, and translation through `translate`;
- document upload to storage;
- POPIA deletion cascading through all tables.
