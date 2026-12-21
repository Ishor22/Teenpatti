# Play Console guide: what was prepared and what you must do

Nothing below has been done in Play Console by Claude; it has no access to it.

## 0. Blockers to check first
1. Developer account verified (identity, and phone/device verification if shown).
2. Account type: Personal accounts created after 13 Nov 2023 must run a closed test with at least 12 testers opted in for 14 continuous days before applying for production access. Organization accounts are not subject to this. Check Play Console > Dashboard.
3. Public support email: ishwarchhetri2055@gmail.com (you chose this; it will be visible on the store page). Personal account: confirm your creation date as described in section 6.

## 1. Upload key and secrets (never commit these)
- Back up `teenpatti-upload-key.jks` and the passwords (two places, offline).
- GitHub > repo > Settings > Secrets and variables > Actions: add
  `ANDROID_UPLOAD_KEYSTORE_BASE64` (contents of ANDROID_UPLOAD_KEYSTORE_BASE64.txt), `ANDROID_UPLOAD_STORE_PASSWORD`, `ANDROID_UPLOAD_KEY_ALIAS` (`teenpatti-upload`), `ANDROID_UPLOAD_KEY_PASSWORD`.
- Actions > "Play release (AAB)" > Run workflow with *publish_github_release* ticked. It builds, signs, runs the checks and attaches the signed `.aab` and `.apk` to release v1.0.0.
- Upload certificate SHA-256: `10:22:2F:B6:4C:65:96:DD:AF:E8:B6:18:17:39:1A:8F:EA:C0:1E:8F:AF:C4:5A:A0:7C:BA:4D:10:49:D2:A5:7D`.
- Prefer your own key? Generate it yourself (`keytool -genkeypair ... -keyalg RSA -keysize 4096`) and put that in the secrets instead.

## 2. Create the app
Play Console > Create app: name *Teen Patti Offline*, language, **Game**, **Free**, accept declarations. Opt in to **Play App Signing** when you do the first upload (Google keeps the app signing key; yours is the upload key).

## 3. Declarations (answers verified from the source)
- **Privacy policy:** https://teenpatti-download.vercel.app/privacy
- **Ads:** No. The app has no ad SDK.
- **App access:** All functionality available without login.
- **Data safety:** No data collected, no data shared. The app has no network code. Its only dependencies are shared_preferences and audioplayers (local assets). Data stays on device and is not sent anywhere. Answer "does your app collect or share any of the required user data types" = **No**.
- **Content rating (IARC):** Answer honestly. The game simulates gambling (card betting with virtual chips, no real money). Choose "simulated gambling: yes". No real-money gambling, no user-to-user communication, no location sharing, no purchases. Expect a mature/teen rating.
- **Target audience:** **18 and over only.** Do not select children under 13 and do not opt into Families, because simulated gambling is not allowed there.
- **Gambling declaration:** "My app is not a real-money gambling app"; it is a social casino-style/simulated game.
- Government app: no. Financial features: none. Health: none. News: no.

## 4. Testing and release
1. Testing > Internal testing: create release, upload the signed `.aab`, add your own email as tester, roll out. Install from the opt-in link and play.
2. If a closed test is required: Testing > Closed testing > create track, upload the same AAB (or newer versionCode), add a tester list (email list or Google Group) with 12+ real people, send them the opt-in link. They must stay opted in for 14 days. You cannot fake this.
3. After 14 days: Dashboard > Apply for production, answer the questions honestly (how testing went, what changed).
4. Production > create release > upload > review summary > "Send for review".
5. Review can take a few days. Status flow: Uploaded > In review > Approved > Available on Google Play.

## 5. Pre-launch report
Check Testing > Pre-launch report after the first track release; fix crashes and policy findings, bump `version` in `app/pubspec.yaml` (`1.0.0+10001`) and rebuild.

## 6. Where to find your account creation date (personal account)
Play Console > Settings (gear, bottom left) > Developer account > Account details, or the account's welcome/payment email from Google ("Welcome to Google Play Console", the one confirming the one-off registration fee). If the date is after 13 Nov 2023, the closed test (12+ testers, 14 continuous days) is mandatory. Play Console > Dashboard also shows a "Test your app with at least 12 testers for 14 days" task when it applies. If it shows that task, you are subject to it.
