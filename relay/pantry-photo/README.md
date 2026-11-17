# BrightDoor pantry photo relay

A Cloudflare Worker (free plan) that takes a pantry photo from the app, asks
Google's Gemini API (free tier) which food items are in it, and returns them as
JSON. It holds the Gemini key so the key never ships in the app. Photos are not
stored.

- URL: `https://brightdoor-pantry-photo.brightdoor.workers.dev/v1/pantry-photo`
- Request: `POST`, `Content-Type: image/jpeg`, body is the JPEG (max 1.5 MB),
  headers `X-BrightDoor-App: brightdoor-ios-1` (fixed, not a secret) and
  `X-BrightDoor-Install: <random per-install id, 16-64 chars [A-Za-z0-9-]>`.
- Success: `200 {"items":[{"name","quantity?","brand?","confidence"}],"remainingToday":n}`
- Errors: `{"error":{"code","message"}}` — `daily_limit` (429), `busy` and
  `daily_cap` (503), `too_large` (413), `bad_image` / `bad_install_id` (400),
  `forbidden` (403), `unsupported_type` (415), `upstream_error` (502).

Limits (see `wrangler.toml`): 20 photos per install per day; each model capped
at 400/day (free tier is 500/day) and 8/minute (free tier is 10/minute). The
primary model is `gemini-3.5-flash-lite`, falling back to
`gemini-3.1-flash-lite`. Days follow Google's reset at midnight Pacific.
Counts live in one SQLite-backed Durable Object (free plan) and only the
current day is kept.

## Deploy

```sh
cd relay/pantry-photo && npm install
export CLOUDFLARE_ACCOUNT_ID=...   # BrightDoor Cloudflare account
export CLOUDFLARE_API_TOKEN=...    # never commit
npx wrangler deploy
npx wrangler secret put GEMINI_API_KEY   # paste via stdin; never commit
```
