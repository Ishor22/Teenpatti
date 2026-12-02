# Teen Patti

An original Teen Patti card game for Android, with online multiplayer, local hotspot play, bot practice, and a public download website.

- **Package:** `com.ishor22.teenpatti` · **Version:** 1.0.0 · **Min Android:** 7.0 (API 24) · **Engine:** Unity 6 (C#)
- **Points are virtual game points only.** There is no real-money play, deposit, withdrawal or cash conversion.

## Repository layout

| Path | What it is |
|---|---|
| `backend/` | Node.js + TypeScript authoritative server: matchmaking, server-side dealing, points ledger, WebSocket hub, PostgreSQL store |
| `backend/db/schema.sql` | PostgreSQL schema (accounts, append-only ledger with idempotency keys, match records) |
| `unity/TeenPatti/` | Unity 6 project. `Assets/Scripts/Core` (rules and table, no engine dependency), `Hotspot` (local host/client), `Online` (REST/WebSocket client), `UI` (screens), `Editor/BuildScript.cs` (CI build entry), `Tests/EditMode` |
| `tools/core-tests/` | .NET test runner that compiles the Unity core and Hotspot code directly (1.8M+ checks, including real loopback sockets) |
| `tools/unity-tests/` | Runs the Unity EditMode NUnit tests against the core |
| `tools/unity-compile/` | Type-checks the Unity UI against compile-only API stubs |
| `tools/online-itest/` | Runs the real C# online client against a running backend |
| `website/` | Static download site for Vercel. Reads `website/data/release.json` |
| `.github/workflows/` | `ci.yml` (tests), `android-release.yml` (Unity build, verify, GitHub Release, website), `website.yml` (deploy) |

## Architecture in one paragraph

Every game outcome is decided by an authoritative table: the server for online play, the host phone for Hotspot. Cards are dealt only by that table. Clients receive a *view* containing only what that viewer may see; other players' hidden cards are never sent. Online matchmaking timers (10 s search, 5 s bot countdown) run on the server, so a phone's clock is never trusted. Main-account points live in a server ledger with idempotency keys and a non-negative balance constraint. Hotspot chips are held in memory by the host and are not connected to the wallet code at all: the Hotspot assembly does not reference the online code, so the separation is enforced by the build, not by hiding a button.

## Matchmaking rules (implemented in `backend/src/online/matchmaker.ts`)

1. A player joins; a 10-second search window opens (server timer).
2. Any other human who joins during the window plays with them. No bot is added when a human has joined.
3. At 10 s: two or more humans start immediately with humans only. If only one human is present, exactly **one** bot is added and a 5-second countdown runs; the match starts when it ends.
4. A human who joins during the bot countdown removes the bot, and the match starts with humans only.
5. Five humans start at once. There is never more than one bot.

## Verification status (honest)

| Check | Status |
|---|---|
| Backend unit + integration tests (rules, all 22,100 three-card hands, chip conservation over random matches, timers, wallet concurrency, auth) | **Run here: pass** (`npm test` in `backend/`) |
| PostgreSQL wallet against a real PostgreSQL 16 server (20 concurrent debits, no overdraft, idempotent keys) | **Run here: pass** |
| Compiled server boots with `DATABASE_URL` and serves health, guest, balance, history | **Run here: pass** |
| C# rules, table engine, bot, Hotspot host/client over loopback (join, reject bad code, auto-start, hidden cards, reconnect, 5-player cap, port-in-use) | **Run here: pass** (`tools/core-tests`) |
| Unity EditMode tests, run with NUnit 3 outside the editor | **Run here: 4/4 pass** |
| C# online client against the live backend (10 s search, one bot, 5 s countdown, buy-in debit, no bot-card leak, parser) | **Run here: 20/20 checks pass** |
| Unity UI compiles against API stubs | **Run here: pass** (stubs only; not the real engine) |
| Download website renders at 390 px and 1280 px, no horizontal scroll, button disabled until a release exists | **Run here: pass** (Chromium) |
| Unity editor build of the APK/AAB, Android installation, on-device play | **Not run.** This environment has no Unity editor, no Unity licence and no Android SDK. Needs CI (see below). |
| Hotspot on two real phones, Android hotspot behaviour | **Not run.** Needs two Android devices. |
| Vercel deployment | **Not verified.** See `docs/RELEASE.md`. |
| Game screenshots | **None yet.** The site's art is an illustration, labelled as such, until a device build exists. |

## Running locally

```bash
# Backend
cd backend && npm ci
TP_AUTH_SECRET=$(openssl rand -hex 32) PORT=8080 npm run dev     # in-memory points (dev only)
# With PostgreSQL:
DATABASE_URL=postgres://user:pass@host/db TP_AUTH_SECRET=... npm start

# Tests
cd backend && npm test
TEST_DATABASE_URL=postgres://user:pass@host/disposable_db npm test   # enables the Postgres test (it drops tables: use a disposable DB)
dotnet run --project tools/core-tests/CoreTests.csproj
dotnet test tools/unity-tests/UnityTests.csproj
```

## Configuration and secrets

No secret is committed. Required GitHub Secrets (see `docs/RELEASE.md` for how to create each):

- `UNITY_LICENSE`, `UNITY_EMAIL`, `UNITY_PASSWORD`: Unity activation for CI
- `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASS`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_ALIAS_PASS`: release signing
- `VERCEL_TOKEN`, `VERCEL_ORG_ID`, `VERCEL_PROJECT_ID`: website deploy

Backend runtime secrets (set on the host, never in git): `TP_AUTH_SECRET` (≥32 chars), `DATABASE_URL`, `DATABASE_SSL`.

The Unity client points at `GameConfig.BackendBaseUrl` (currently an Android-emulator address, `http://10.0.2.2:8080`). **Set it to the deployed backend's HTTPS URL before a release build.**

## Known limitations of this version

- Guest accounts only (no email/social sign-in yet). Points belong to the guest account on the server.
- Chat, Gift and Tip buttons are clearly labelled placeholders.
- Profile pictures are generated initials (no uploads yet).
- Hotspot play needs the host to enable the phone's hotspot in Android Settings; the app cannot switch it on itself. On phones that block the required network features, the app shows an error instead of pretending to connect.
- A player with fewer chips than the boot leaves the table, and their remaining chips are settled to the main account.
- The backend is not deployed by this repository. It is ready to run in a container (`backend/Dockerfile`).
