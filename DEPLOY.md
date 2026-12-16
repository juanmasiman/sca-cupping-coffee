# Deploying to lento.cafe

## Open to-dos

- [x] **Custom SMTP** — sending through Google Workspace (`smtp.gmail.com`, port 465) with an app password, from `jm@lento.cafe` as "LENTO! Cupping". Delivers to the inbox because lento.cafe is already SPF/DKIM-authenticated for Google.
- [ ] **Paste the branded sign-in email into Supabase.** Authentication → Emails → **Magic Link**. Replace **both** fields: the subject (default is "Your sign in link") with `Your lento sign-in code · Tu código para entrar a lento` — bilingual, because Supabase sends one template to everyone; lowercase, as the brand is written everywhere else, and the body with `server/email-magic-link.html` from this repo. Not cosmetic — the default body contains only `{{ .ConfirmationURL }}`, so the **6-digit code does not appear in the email** until this is done.
  - **About the template:** it uses `{{ .Token }}` for the code, and `{{ .RedirectTo }}?token_hash={{ .TokenHash }}&type=email` for the button. The button returns to the lento.cafe page the person signed in from, and `shared/account.js` finishes the sign-in there after one tap. A mail scanner opening the link cannot spend it, and the link is never on Supabase's own `*.supabase.co` address: a lento.cafe mail asking you to sign in somewhere else reads as phishing, and that is what sent the first test to junk. The file is a whole HTML document with no comments, because comments are mailed too. Colours come from `public/shared/tokens.css`.
  - **Redirect URLs:** Supabase → Authentication → URL Configuration → Redirect URLs must list each entry point (see section 5 below: `/herramientas/`, `/cupping/`, `/espresso/`, `/filter/`), or `{{ .RedirectTo }}` falls back to the Site URL (`https://lento.cafe`).
- [x] **Google sign-in** — OAuth client wired into Supabase and working.
- [x] **Google consent screen** — closed as good enough. It names the Supabase project URL because Supabase owns the OAuth callback; app-name branding is set, and no logo was uploaded deliberately, since that pushes the app into Google's verification queue for no real gain. Email is the primary sign-in and is fully lento-branded, so few people meet this screen. Removing the URL entirely would need Supabase's paid Custom Domains add-on; revisit only if it starts costing credibility with paying customers.
- [ ] **`hello@lento.cafe` sender**, named "lento". One sign-in serves cupping, espresso and filter, so the address is not "cupping@" (that alias exists and is left alone), and replies to a sign-in mail ("I didn't get the code") should reach someone, so it is not a no-reply. Steps: add `hello` as an alternate address on your user in Google Admin; add it under Gmail → Settings → Accounts → **Send mail as**, with name `lento` (SMTP `smtp.gmail.com`, 465, SSL, the existing app password — Gmail's SMTP refuses a From it has not verified); then set Supabase → Authentication → Emails → SMTP Settings → Sender email `hello@lento.cafe`, Sender name `lento`.
- [x] **Security review** — done in code (November 2026):
  - **Escaping:** text other people supply is escaped everywhere it is shown. That covers a leader's coffee names and origin details, cupper names on the live table, and score codes pasted in from other cuppers. Checked by loading hostile names, details and notes through the share link, the live table and score codes, then going through every screen: nothing executed.
  - **Keys:** the client ships only the `anon` key, and both tables have row-level security on.
  - **Worker headers:** every response now carries `nosniff`, no framing (`frame-ancestors 'none'`), a strict referrer policy and HSTS.
  - **Rate limits:** minting, looking up and joining live codes are limited per address (the `LIMITER` binding in `wrangler.jsonc`, 60 a minute).
  - **Table size:** the 60-seat cap is now exact; it used to allow a 61st seat.
  - **Schema:** the update policies say `with check`, and rows are capped at 256 KB.
- [ ] **Re-run `server/supabase-schema.sql`** in the Supabase SQL editor once, to add the update `with check` and the row-size limits to the live project. It is safe to re-run: nothing is dropped and no existing row is checked.
- [ ] **Confirm row-level security on the live project:** in Supabase, open Table Editor → `cuppings` and `records`; each should show "RLS enabled". This could not be checked from the review environment.
- [ ] **Not yet done, deliberately:** a full Content-Security-Policy. It needs the inline scripts and styles moved into files first.
- [ ] **Full UX/UI review pass.**


The whole site is one Cloudflare Worker: it serves the static files in `public/` and the cupping live-code API at `/cupping/api/*`. No build step, no second project.

```
public/index.html          → lento.cafe          (LENTO! coffee-cart page + instant quote)
public/herramientas/       → lento.cafe/herramientas (the tools' front door: account, links to the three apps)
public/cupping/            → lento.cafe/cupping  (the app)
worker/index.js            → lento.cafe/cupping/api/*
wrangler.jsonc             → Worker config
```

## 1. Point lento.cafe at Cloudflare

Add the domain in the Cloudflare dashboard and set your registrar's nameservers to the two Cloudflare gives you. DNSSEC must be **off** at the registrar during the switch. Wait until the domain shows **Active** — a freshly registered domain can take a few hours.

## 2. Deploy the Worker

Workers & Pages → **Create → Workers → Import a repository** → `juanmasiman/sca-cupping-coffee`, production branch `main`. Cloudflare reads `wrangler.jsonc`, so leave the build command empty. Each push to `main` redeploys automatically.

You get a `*.workers.dev` URL immediately — the real site, testable before the domain is ready.

**Before every push that touches `public/index.html`:** run `python3 scripts/csp-hash.py --write`. The cart page's Content-Security-Policy (`public/_headers`, rule for `/`) allows its inline `<script>` only by hash; if the script changes and the hash doesn't, the browser blocks it and the cotizador stops working. `python3 scripts/csp-hash.py` alone just checks.

Unknown paths get `public/404.html` with a 404 status (`"not_found_handling": "404-page"` in `wrangler.jsonc`; the Worker hands non-API requests to `env.ASSETS.fetch`, which applies it).

## 3. Attach the domain

In the Worker → **Settings → Domains & Routes → Add → Custom domain** → `lento.cafe`. Cloudflare creates the DNS record itself. Add `www.lento.cafe` the same way if you want it.

## 4. Turn on live join codes (optional)

Live codes are the Apple-TV-style 4-digit codes for joining a cupping. Without them, QR codes and share links still work — they carry the session data themselves — and the app hides the live-code UI automatically.

1. Storage & Databases → **KV → Create namespace**, name it `CUPPINGS`, and copy its **namespace ID**.
2. In `wrangler.jsonc`, uncomment the `kv_namespaces` block and paste the ID:

```jsonc
"kv_namespaces": [
  { "binding": "CUPPINGS", "id": "your-namespace-id" }
]
```

3. Commit and push — the Worker redeploys with KV attached.

Codes expire after 12 hours; nothing else is stored.

## 5. Sign-in and cloud sync (optional)

One account across all three instruments. Without it, every tool keeps its
history on the device it was logged on and says so; with it, the cupping
history, the shot log and your kit follow you to any device you sign in on.
Nothing else changes — all three work signed out, with no signal, for ever.

1. Create a free project at [supabase.com](https://supabase.com).
2. SQL Editor → run `server/supabase-schema.sql`. It creates two tables with
   row-level security: `cuppings` (the cupping sheet's own history) and
   `records` (everything else, keyed by tool and record id). It is safe to
   run on a project that already has `cuppings` — every statement creates
   what is missing or replaces a policy with an identical one, and no row is
   touched.
3. Authentication → URL Configuration → **Site URL**: `https://lento.cafe/cupping/`,
   and add all four entry points to **Redirect URLs**:

   ```
   https://lento.cafe/herramientas/
   https://lento.cafe/cupping/
   https://lento.cafe/espresso/
   https://lento.cafe/filter/
   ```

   Sign-in returns you to the page you started from, so a URL that is not on
   that list comes back to the Site URL instead — which looks like being
   dumped in the cupping sheet after signing in from the tools' front door.
   Since December 2026 that front door is `https://lento.cafe/herramientas/`
   (the bare `https://lento.cafe/` is now the coffee-cart page, which has no
   sign-in), so the old `https://lento.cafe/` entry can be replaced by it.

   Leave wildcards out. Tokens come back in the URL fragment, so an entry
   like `https://**` means a crafted sign-in link can hand somebody's session
   to another origin. For local work, add the exact localhost URL while you
   need it and take it out again.
4. **Google provider** (free): in [Google Cloud Console](https://console.cloud.google.com) create a project → OAuth consent screen (External) → Credentials → OAuth client ID (Web application), with authorized redirect URI `https://<project-ref>.supabase.co/auth/v1/callback`. Paste the client ID and secret into Supabase → Authentication → Providers → Google.
5. **Email magic links** work out of the box using Supabase's built-in mailer, which is rate-limited to a few messages an hour. Before real launch, add free SMTP (Resend, Brevo) under Authentication → SMTP settings so mail comes from `hello@lento.cafe`.
6. Put the project URL and anon key into `public/shared/config.js` — one file,
   read by all three tools:

```js
window.SUPABASE_URL = 'https://<project-ref>.supabase.co';
window.SUPABASE_ANON_KEY = '<anon public key>';
```

The anon key is meant to be public — row-level security is what protects user
data. The `service_role` key is not, and must never go in this file or any
other file served to a browser: it bypasses every policy in the schema.

## Sending sign-in email from lento.cafe

Supabase's built-in mailer is shared, rate-limited to a few messages an hour, and has poor sender reputation — mail lands in junk, where spam scanners follow the sign-in link and consume its one-time token. Custom SMTP fixes all of that.

### Quickest unblock: Resend's test sender (no DNS)

Supabase locks email-template editing until custom SMTP exists, and Resend will send from `onboarding@resend.dev` with no domain verification — but **only to the address you signed up with**. That is enough to unlock the templates and test your own sign-in:

1. Sign up at [resend.com](https://resend.com).
2. **API Keys → Create API Key** (sending access). Copy it.
3. Supabase → **Project Settings → Authentication → SMTP Settings** → enable Custom SMTP: host `smtp.resend.com`, port `465`, username `resend`, password = the API key, sender email `onboarding@resend.dev`, sender name `lento`.
4. Save. Template editing unlocks — paste `server/email-magic-link.html` into Authentication → Emails → Magic Link.

Then verify the domain below to send to anyone from `hello@lento.cafe`.

### Full setup: verify lento.cafe

**Resend** (free: 3,000 emails/month, 100/day) with the domain already on Cloudflare:

1. Sign up at [resend.com](https://resend.com) → **Domains → Add Domain** → `lento.cafe`.
2. Resend shows a set of DNS records. Add each one in Cloudflare → lento.cafe → **DNS → Records → Add record**, copying the type, name and value exactly. They are typically:
   - an **MX** record on a `send` subdomain (bounce handling),
   - a **TXT** SPF record on that same subdomain,
   - a **TXT** DKIM record at `resend._domainkey`.

   MX and TXT records have no proxy option, so there is nothing to toggle.

   > **Do not touch the existing MX records on the root domain** — those are Google Workspace, and changing them breaks your mail. Resend deliberately uses a subdomain so the two coexist.
3. Back in Resend, click **Verify**. Usually a few minutes.
4. Resend → **API Keys → Create API Key** (send access is enough). Copy it — it is shown once.
5. Supabase → **Project Settings → Authentication → SMTP Settings** → enable **Custom SMTP**:
   - Host `smtp.resend.com`
   - Port `465`
   - Username `resend`
   - Password: the API key from step 4
   - Sender email `hello@lento.cafe`
   - Sender name `lento`
6. Save, then send yourself a sign-in code from the app to confirm it arrives in the inbox.
7. Supabase → Authentication → **Rate Limits** → raise the email limit, which the built-in mailer had pinned low.

Brevo (300/day free) works the same way if you prefer it; only the host and credentials differ.

## Local development

```sh
npx wrangler dev
```

Serves the site and API at `http://localhost:8787`. The app derives its own URLs from wherever it's served, so QR codes and API calls work on localhost, on `*.workers.dev`, and on lento.cafe with no config changes.
