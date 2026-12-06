# Contextual Translator API — Rust

Drop-in replacement for `../server` (Node/Express). Same routes, same JSON,
same auth rules, so the Flutter client needs **no changes**.

## Why

- One static binary instead of `node_modules` (23 MB) + a Node runtime.
- The translator is I/O-bound, so the win is operational: small image, no
  dependency drift, `scp` + systemd instead of `npm install` on the server.
- Verified parity: 21 contract tests and a smoke script cover every endpoint
  the client calls.

Measured on the development machine (release, `opt-level=z`, LTO, strip):

| | Node | Rust |
|---|---|---|
| Runtime payload | 23 MB `node_modules` | single binary, ~4.5 MB |
| `cargo test` | — | 22 tests, < 0.1 s |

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

Requests send `max_completion_tokens` (not the legacy `max_tokens`, which
reasoning models reject) and `reasoning_effort`. The translation budget is 4096
tokens because a reasoning model may spend part of it on hidden tokens before
writing the answer.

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
cargo test              # 21 contract tests, no network required
./scripts/smoke.sh      # against a running instance
```

## Route map

Identical to the Node server:

| Method | Path | Notes |
|---|---|---|
| GET | `/health` | store status |
| GET | `/api/config` | preset contexts |
| POST | `/api/translate` | deploy.com proxy |
| POST | `/api/translate/predict` | ghost text, soft-fails to `""` |
| GET | `/api/ban/status` | `{ banned: bool, … }` |
| GET | `/api/admin/incidents` | admin |
| GET | `/api/admin/access-control` | admin, `{ bannedUsers, bannedDevices, bannedIPs }` |
| POST | `/api/admin/bans` | admin, creates warning too |
| DELETE | `/api/admin/bans/:type/:value` | admin |
| GET | `/api/admin/bans/check` | admin |
| GET | `/api/admin/warnings` | admin |
| POST | `/api/admin/warnings/dismiss` | admin |
| GET | `/api/notifications` | targeted to caller |
| GET | `/api/notifications/all` | admin |
| POST | `/api/notifications/send` | admin |
| POST | `/api/notifications/:id/read` | |
| DELETE | `/api/notifications/:id` | admin |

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

## Security note

`BYPASS_AUTH=true` (or `NODE_ENV=development`) makes **every** caller an admin,
exactly as in the Node server. The Flutter app relies on this for local dev.
Never enable it on a public host — the smoke script depends on it, but a
non-bypass deployment simply needs a real Google ID token.

## Deploy

```bash
docker compose up -d --build
```

`docker-compose.yml` binds to `127.0.0.1:3214`; put Caddy/nginx in front. The
container is `debian:trixie-slim` with `ca-certificates` (needed for TLS to
deploy.com and Google) and runs as a non-root user.

Without `MONGO_URI` the store is in-memory and resets on restart — fine for a
single box, not for anything you care about.

## Switching over

The Flutter client points at `ApiConstants` (`lib/core/constants/api_constants.dart`).
Stop the Node container, start this one on the same port, done. Both use the
same MongoDB schema, so existing bans and notifications carry over.
