# home-lab — quick map

Short index, loaded into every request, so keep it short. Every route,
snapshot field and wire shape lives in **`docs/api-map.md`**: read the
section for the area you're changing before you touch it, and update it in
the same PR. Conventions and rationale live in `.claude/CLAUDE.md`. The
README is the human-facing guide.

## Stack (verified against package.json)

Node server on `node:http` (no framework, no runtime dependencies) ·
TypeScript **5.9** (tests only) · Vitest **3** · Node **20.12+**. The React
web page was removed 2026-11-26: the native apps in `ios/` replaced it.

## Commands

- Run: `npm start` → http://127.0.0.1:4180 (sample data unless `DATA_SOURCE=live`)
- `npm run typecheck` · `npm test`

## Where things are

- **Routes:** `server/app.mjs` (`/api/snapshot`, `/api/actions/*`, `/api/jarvis/*`, `/api/home/control`, `/api/digest/refresh`, `/api/money/picks`, `/reports/<id>`). Writes need header `x-home-lab: 1`; personal ones also forward `Tailscale-User-Login` to Jarvis.
- **Request checks and Jarvis mapping:** `server/sources/*.mjs`, one file per area (history, sleep, playbooks, step-types, notices, location, phone, memory-graph, nutrition, reports, jobs, system, claude-usage, local-usage, home, gpu, digest, offers).
- **Metrics page:** `GET /` = `server/metrics-page.mjs`: plain HTML, no scripts.
- **Talk:** `server/talk.mjs` (WebSocket proxy, wired in `server/index.mjs`); wire format in `ios/Sources/JarvisKit/Talk.swift`.
- **Shell:** `server/shell.mjs` → ttyd (`deploy/ttyd.service`), `SHELL_USERS` only.
- **Sources:** `server/sources/mock.mjs` (default) and `live.mjs`, picked in `server/app.mjs createSource`. **Changing the snapshot shape → update BOTH, plus the Swift side in `ios/Sources/JarvisKit`.**
- **Config/env:** `server/config.mjs`; all vars in `.env.example`.
- **Tests:** `tests/unit/*` (Vitest); `tests/unit/helpers.ts callApi` drives the handler without a port.
- **Deploy:** `deploy/home-lab.service` or `Dockerfile` + `docker-compose.yml`; CI `.github/workflows/ci.yml` merges passing non-draft PRs into `dev`, then fast-forwards `main`.
- **Apps:** `ios/` (SwiftUI, TestFlight internal only); details in `ios/README.md` and `docs/api-map.md`.

## The PC

jarvis: Windows 11 + Ubuntu 24.04 in WSL 2 (user `dwong`, systemd on,
mirrored networking), 32 GB RAM (WSL capped at 18), RTX 3060 12 GB. Home
Assistant in Docker at 192.168.68.94:8123. Ollama with ornith-1.5:9b as
Jarvis's local model. This server at https://jarvis.snakebird-ph.ts.net,
Jarvis agent at :8443 (systemd unit `jarvis`; `systemctl restart jarvis`
works without a password).

**Never** open, read or print `~/jarvis/data/memory.md` or
`/srv/open-webui/data/webui.db` unless Dylan asks in that conversation.
