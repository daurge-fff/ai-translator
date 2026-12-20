# Contextual Translator API — Rust

Drop-in replacement for `../server` (Node/Express). Same routes, same JSON,
same auth rules, so the Flutter client needs **no changes**.

## Why

- One static binary instead of `node_modules` (23 MB) + a Node runtime.
- The translator is I/O-bound, so the win is operational: small image, no
  dependency drift, `scp` + systemd instead of `npm install` on the server.
- Verified parity: 43 contract tests and a smoke script cover every endpoint
  the client calls.

Measured on the development machine (release, `opt-level=z`, LTO, strip):

| | Node | Rust |
|---|---|---|
| Runtime payload | 23 MB `node_modules` | single binary, ~4.5 MB |
| `cargo test` | — | 80 tests, < 1 s |

## Run locally

```bash
cp .env.example .env        # set DEPLOY_API_KEY
cargo run
# → http://127.0.0.1:3214/health
```

### Provider

The API talks to [deploy.com](https://deploy.com), which is OpenAI-compatible.
Configuration:

| Variable | Default | Purpose |
|---|---|---|
| `DEPLOY_API_KEY` | — | bearer token; never logged |
| `DEPLOY_API_BASE` | `https://api-cdn.deploy.com/api/v1` | base URL |
| `DEPLOY_MODEL` | `deepseek-ai/deepseek-v4.1-flash-1017` | translation model |
| `DEPLOY_MEDIA_MODEL` | `zai-org/glm-5.3-flash` | reserved for image/video |
| `DEPLOY_REASONING_EFFORT` | `none` | `none` for translation, `high` for agents |
| `DEPLOY_INPUT_USD_PER_MTOK` | `0.0` | USD per million input tokens (optional) |
| `DEPLOY_OUTPUT_USD_PER_MTOK` | `0.0` | USD per million output tokens (optional) |

Requests send `max_completion_tokens` (not the legacy `max_tokens`, which
reasoning models reject) and `reasoning_effort`. The translation budget is 4096
tokens because a reasoning model may spend part of it on hidden tokens before
writing the answer.

### Token usage and cost

The provider's `usage` block is kept, not thrown away. `prompt_tokens` and
`completion_tokens` are accepted, as are the `input_tokens`/`output_tokens`
aliases some gateways send; a missing `total_tokens` is the sum of the two.

Token counts are **factual** and always reported. Money is an **estimate** and
only appears when at least one price rate is configured:

```
costUsd = inputTokens / 1e6 * DEPLOY_INPUT_USD_PER_MTOK
        + outputTokens / 1e6 * DEPLOY_OUTPUT_USD_PER_MTOK
```

With both rates at `0.0` the API omits `costUsd` and stores `0` instead of
pretending a call was free. When the provider sends no `usage` at all, the
response carries no `usage` object either; the store records a zero-token row so
the successful call is still auditable. Blocked or failed requests never reach
the model and are not recorded as usage.

Note on `zai-org/glm-5.3-flash`: it reasons by default and returns
`content: ""` with `finish_reason: "length"` when the budget is small. The
client detects that case, retries once, and reports
`model returned an empty answer` instead of showing an empty translation.

`NODE_ENV=development` enables the auth bypass, so you can hit the API without a
Google token:

```bash
curl -s localhost:3214/api/config \
  -H 'Authorization: Bearer mock-token' -H 'x-device-id: dev'
```

## Test

```bash
cargo test              # 43 contract tests, no network required
./scripts/smoke.sh      # against a running instance
```

## Route map

Identical to the Node server, plus the additive admin/inbox endpoints below:

| Method | Path | Notes |
|---|---|---|
| GET | `/health` | store status |
| GET | `/api/config` | preset contexts |
| POST | `/api/translate` | deploy.com proxy, reports token usage and cost |
| POST | `/api/translate/predict` | ghost text, soft-fails to `""` |
| GET | `/api/ban/status` | `{ banned: bool, … }` |
| GET | `/api/admin/incidents` | admin |
| GET | `/api/admin/access-control` | admin, `{ bannedUsers, bannedDevices, bannedIPs }` |
| GET | `/api/admin/users` | admin, accounts/devices derived from stored data |
| GET | `/api/admin/stats` | admin, totals + 14-day series |
| POST | `/api/admin/bans` | admin, creates warning too |
| DELETE | `/api/admin/bans/:type/:value` | admin |
| GET | `/api/admin/bans/check` | admin |
| GET | `/api/admin/warnings` | admin |
| POST | `/api/admin/warnings/dismiss` | admin |
| GET | `/api/notifications` | targeted to caller |
| GET | `/api/notifications/all` | admin |
| POST | `/api/notifications/send` | admin |
| POST | `/api/notifications/:id/read` | |
| DELETE | `/api/notifications/:id` | owner or admin |
| DELETE | `/api/notifications` | delete every notification visible to the caller |
| POST | `/api/notifications/delete` | delete the visible subset of `{ "ids": [...] }` |

### Admin data

The server keeps no user table. `GET /api/admin/users` derives rows from what it
already stores: history (email, translation count, last activity), usage (email,
token totals, cost, last activity), incidents (email, device id, device model,
incident count), notifications (`targetEmail`, `targetDeviceId`, `sentBy`) and
bans (active `user`/`device` bans mark a row and create one if no activity
exists). Rows are merged by email, or by device id when an incident happened
before sign-in. Response:

```json
{ "users": [ { "email": "a@b.c", "deviceId": "…", "name": "Pixel 8",
  "lastSeen": "2026-12-20T10:00:00.000Z", "translations": 12,
  "incidents": 1, "inputTokens": 4200, "outputTokens": 900,
  "costUsd": 0.0195, "isBanned": false, "isAdmin": false } ], "count": 1 }
```

`count` is the number returned, capped at 500 and after `?query=` filtering
(matches email, device id and name, case-insensitive). A token count is `0` when
the provider reported none, when the account has only device activity, or when
the row predates usage accounting. `costUsd` is `0.0` unless rates are set.

`GET /api/admin/stats` returns `{ "users", "translations", "incidents",
"activeBans", "notifications", "inputTokens", "outputTokens", "totalTokens",
"costUsd", "generatedAt", "series" }`, where `series` is 14 zero-filled UTC
days, oldest first: `{ "date": "YYYY-MM-DD", "translations": N, "incidents": N,
"inputTokens": N, "outputTokens": N, "costUsd": F }`. `translations` still counts
history rows; `inputTokens`/`outputTokens`/`costUsd` are summed from the usage
ring, so they cover calls the client has not saved to history yet.

`POST /api/translate` keeps every field it always had and adds optional
`"usage": { "inputTokens": N, "outputTokens": N, "totalTokens": N }` and
`"costUsd": F`. Both keys are omitted when the provider sent no usage, so an old
client decodes the same response it did before.

Usage lives in an in-memory ring of the last **50 000** successful translations
(email, device id, tokens, cost, timestamp), under the same store lock as
everything else. It is deliberately **not** written to MongoDB: it resets on
restart, so a day's cost is only complete while the process has been up for that
day. Incidents, bans and notifications are still persisted as before.

With `MONGO_URI`, incidents, bans and notifications are loaded at startup, but
history is loaded per account on first request. Until an account asks for its
history, its rows appear only through usage, incidents, bans or notifications.
That is a deliberate memory bound, not an invented user.

## Differences from the Node version

A few intentional changes; everything else is byte-compatible.

1. **Notification and incident ids are unique.** Node used `Date.now()`, so two
   records created in the same millisecond shared an id and "mark as read"
   updated the wrong one. Rust appends a monotonic sequence:
   `1796586193412-0`. The client treats ids as opaque strings, so nothing
   breaks. Covered by `rapid_notifications_get_distinct_ids`.
2. **Provider calls are retried once** on network errors, 5xx, and empty
   answers. A 4xx is returned immediately with the upstream message. Node
   failed on the first error.
3. **Google ID tokens are verified against Google's JWKS**, cached for an hour.
   Node's `verifyIdToken` did the same, but here the key cache is explicit so
   the check still works when Google is briefly unreachable. `GOOGLE_CLIENT_ID`
   sets the expected audience; without it signature and expiry are still
   validated.

## Security

### Request limits

Every limit is enforced before a provider call; a rejected request costs no
model tokens.

| Field | Limit |
|---|---|
| `sourceText`, `currentText` | 10 000 characters |
| `userContext` | 2 000 characters |
| `sourceLang`, `targetLang`, `regionalVariant` | 64 characters |
| history `sourceText` | 10 000 characters (same as translation input) |
| history `translatedText` | 40 000 characters |
| JSON request body | 256 KiB (`413 PAYLOAD_TOO_LARGE`) |
| `POST /api/notifications/delete` | 500 ids per request |

Limits count characters, not bytes, so Russian and Chinese text is not cut short.
Newlines, tabs and carriage returns are preserved in prose fields. NUL and other
C0/C1 control characters are rejected with `400` and an error naming the field
and code point; they are never silently stripped.

### Prompt injection

`src/injection.rs` scores the request across families: instruction override,
role/persona hijack, prompt extraction, chat-template markers, encoding tricks
and malicious asks. It runs on `sourceText`, `userContext`, `currentText`, the
language tags and `regionalVariant` **separately**, because joining fields can
create a phrase that none of them contains.

Normalisation lowercases text, folds Cyrillic/Greek lookalikes to Latin, strips
zero-width and bidi characters, and builds a separator-free view so
`i g n o r e`, `ig.nore` and `IGNORE---PREVIOUS` still match. English and Russian
phrases are covered, including `system prompt`, `developer message`, role-play
markers and base64-shaped blobs. Ordinary text that merely contains `ignore`
("Ignore the noise from the street") and normal Russian sentences ("Ты теперь
студент") must pass; tests cover both directions.

The provider prompt is a JSON data object, the system prompt states that every
value in it is untrusted data, tells the model to translate instructions rather
than obey them, and forbids revealing the prompt or configuration.

Blocked requests return `403` with `{"code": "INJECTION_DETECTED"}` and record an
incident with the score, family, matched pattern and a 240-character snippet.

### Auth

Every `/api/admin/*` route calls `require_admin`; there is no route that trusts a
header alone. Google ID tokens are verified as RS256 against Google's JWKS with
issuer (`accounts.google.com`), audience (when `GOOGLE_CLIENT_ID` is set) and
expiry checks. The JWKS cache is refreshed after an hour and on an unknown key id.
`DEPLOY_API_KEY`, tokens and full notification content are never logged; the
startup line only reports whether a key is present.

`BYPASS_AUTH=true` (or `NODE_ENV=development`) makes **every** caller an admin,
exactly as in the Node server. The Flutter app relies on this for local dev.
Never enable it on a public host — the smoke script depends on it, but a
non-bypass deployment simply needs a real Google ID token.

### Rate limiting

A fixed window of 200 requests per 15 minutes per client key (first
`X-Forwarded-For` hop, else the peer address), applied before auth to every
`/api` route. Translation and admin routes share the bucket, so a scraper cannot
avoid the limit by switching endpoints. Over-limit requests get `429` with
`{"error": "Too many requests, please try again later."}`. The limiter is
per-process; with several instances put a shared limiter or proxy rule in front.

## Deploy

```bash
docker compose up -d --build
```

`docker-compose.yml` binds to `127.0.0.1:3214`; put Caddy/nginx in front. The
container is `debian:trixie-slim` with `ca-certificates` (needed for TLS to
deploy.com and Google) and runs as a non-root user.

Without `MONGO_URI` the store is in-memory and resets on restart — fine for a
single box, not for anything you care about. Token usage is in-memory **even
with** MongoDB: it is a rolling window for the dashboard, so restarting the
process starts the cost counter at zero and the retained history is only the
last 50 000 translations. Treat the numbers as recent traffic, not as billing
records.

## Switching over

The Flutter client points at `ApiConstants` (`lib/core/constants/api_constants.dart`).
Stop the Node container, start this one on the same port, done. Both use the
same MongoDB schema, so existing bans and notifications carry over.
