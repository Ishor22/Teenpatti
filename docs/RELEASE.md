# Release checklist and missing configuration

This file lists exactly what is needed to produce and publish a verified 1.0.0 build. Nothing here has been done yet.

## 1. Unity licence (required for any Unity build in CI)
- Use a Unity 6 LTS account with a Personal or Pro licence that allows CI activation.
- Create `UNITY_LICENSE` from the `.ulf` activation file (game-ci documents the exact steps at https://game.ci/docs/github/activation).
- Add `UNITY_EMAIL` and `UNITY_PASSWORD` for that account.
- Check `UNITY_VERSION` in `.github/workflows/android-release.yml` and `unity/TeenPatti/ProjectSettings/ProjectVersion.txt`. The value `6000.0.23f1` was not verified against the current Unity 6 patch list; set it to the exact Unity 6 LTS patch you have licensed.

## 2. Android signing key (required; the build refuses to run without it)
```bash
keytool -genkeypair -v -keystore teenpatti-release.keystore -alias teenpatti \
  -keyalg RSA -keysize 2048 -validity 10000
base64 -w0 teenpatti-release.keystore > keystore.b64   # paste into the secret, then delete both files
```
Keep the `.keystore` file somewhere safe and offline. Losing it means you cannot update the app for existing installs.
Secrets: `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASS`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_ALIAS_PASS`.

## 3. Backend hosting (required for online play)
The backend needs a host with HTTPS and PostgreSQL. It is not deployed by this repository yet. Options: any container host that runs `backend/Dockerfile`, with:
- `TP_AUTH_SECRET` (random, ≥32 chars)
- `DATABASE_URL` (PostgreSQL 14+), `DATABASE_SSL=true`
- `NODE_ENV=production` (the server refuses to start in production without a database)
Then set `GameConfig.BackendBaseUrl` to the public `https://` URL and rebuild.

## 4. Vercel project (required for the website)
- No Vercel project for Teen Patti existed in the connected team when this was prepared (the team has 38 unrelated projects). Create one named `teenpatti-download`, or tell us an existing project to use.
- Create a token with the Vercel dashboard (Account settings > Tokens) and store `VERCEL_TOKEN`, `VERCEL_ORG_ID`, `VERCEL_PROJECT_ID` as secrets.
- The download button activates only after `website/data/release.json` shows `"status": "published"` with a real GitHub Release URL and SHA-256.

## 5. GitHub settings
- Create the `production` environment and require approval for it.
- Allow the `github-actions` bot to push to `main` (the publish job commits `release.json`), or change that job to open a pull request.
- Tag the release: `git tag v1.0.0 && git push origin v1.0.0`.

## 6. Before release
- Run `ci.yml` green on `main`.
- Install the APK on at least one Android 7+ device and one current device; play one online match, one Hotspot room with two phones, and one practice game.
- Confirm the splash screen and app icon (Unity Player Settings still need an icon set in the editor; no icon files are committed).
- Replace `GameConfig.PrivacyPolicyUrl` placeholder if the site is served from a different domain.
