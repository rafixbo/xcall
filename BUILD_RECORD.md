# XCALL — Build Record (v1.0.0+1)

## Repo
- **Final repo:** https://github.com/rafixbo/xcall
- **Previous name:** `rafixbo/raficall` (renamed via `gh repo rename xcall` on 2026-12-04 — same repo, new name)
- **Package:** `com.rafixbo.xcall`
- **App name:** XCALL (was RafiCall in the first draft — renamed before first push)
- **Version:** 1.0.0+1
- **Branch:** main

## Stack (verified versions, 2026-12-04)
- Flutter 3.47.6 (stable), Dart 3.13.5
- sip_ua 1.1.0 · flutter_webrtc 1.7.0 · flutter_callkit_incoming 3.1.6
- firebase_core 5.2.0 · firebase_messaging 17.1.0 · flutter_local_notifications 23.0.4
- flutter_secure_storage 11.2.0 · shared_preferences 2.5.6 · flutter_contacts 2.6.0
- permission_handler 13.0.2 · uuid 4.6.0 · qr_flutter 4.1.0 · record 7.2.0
- provider 6.1.5+1 · path_provider 2.1.5 · collection 1.19.0

## Verification done locally (Linux VM)
- `flutter pub get` — resolved, no conflicts
- `flutter analyze` — clean (1 info: `getToken` deprecation in firebase_messaging 17 — works, info only)
- `flutter test` — 1 smoke test passed
- `flutter build apk --release` — **BLOCKED in this VM**: Gradle daemon starts but
  cannot connect (`A new daemon was started but could not be connected to`,
  daemon registry under /root/.gradle). Environment issue, not a code issue.
  **Local build was not retried; CI is the build path — see below.**

## CI (GitHub Actions — .github/workflows/build-apk.yml)
- Job `android` (ubuntu-latest): analyze + test + universal APK + split-per-ABI APKs
  → artifact `xcall-android-apk-v1`
- Job `windows` (windows-latest): analyze + Windows release build, zipped
  → artifact `xcall-windows-v1`
- CI run: _fill after push_
- APK: _fill after CI green (path, size, sha256, apksigner result)_
- Windows zip: _fill after CI green (path, size, sha256)_

## What was tested
- Headless only: analyze + unit smoke test + CI builds.
- **NOT phone-tested:** no live SIP registration, no live call, no CallKit
  on a real phone, no Windows run. Rafi's live test is owed (see README).

## Known limits (v1)
- SIP over WebSocket (WSS) only — no raw UDP SIP.
- Conference merge disabled (sip_ua has no merge API) — v2 with a server bridge.
- Carrier SMS not in v1 (SIP MESSAGE only).
- Call recording is microphone-only in v1.
- Presence/BLF shows Unknown (no SUBSCRIBE in v1).
- Killed-app push needs a Firebase project + a server-side push gateway
  (client side only in v1).
- Windows: no native CallKit — in-app incoming screen only.
- Call forwarding numbers are stored; enforcement is on the PBX.

## Deliverables
- Repo: https://github.com/rafixbo/xcall
- Source zip: ~/workspace/your_files/xcall-v1-source.zip (secrets stripped — none in repo)
- APK + Windows zip: from CI artifacts (links below after green run)
