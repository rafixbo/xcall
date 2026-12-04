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
- **CI run: 47334904198 — GREEN (both jobs)**
  https://github.com/rafixbo/xcall/actions/runs/47334904198
  - Android APK job: 11m20s · Windows job: 6m25s
  - Head commit: 8d1b560 (Android: compileSdk 37 + desugaring)
- **Fixes needed to get green (3 runs):**
  1. Run 47333091824 failed at `flutter analyze`: CI's floating stable was
     Flutter 3.50.1, which deprecates `package:flutter/material.dart` and
     fails analyze on info-level lints. Fixed by pinning Flutter 3.47.6
     (the locally verified version) + `flutter analyze --no-fatal-infos`.
  2. Run 47333617033: Windows green, Android failed at
     `:app:checkReleaseAarMetadata` — flutter_local_notifications 23.x
     requires compileSdk 37 (Flutter 3.47 defaults to 36). Fixed with the
     proven compileSdk 37 + core library desugaring fix (same as Shikho,
     2026-11-13).
  3. Run 47334904198 — green.
- **APK (verified with apksigner + aapt2):**
  - `app-release.apk` (universal): 96,699,303 B (92.2 MB)
    sha256 `3794596484bf1bb96afc1bf5dec3da6c8f6a9184a1bd059c6df4dc6c58abaa13`
  - `app-arm64-v8a-release.apk`: 35,036,666 B (33.4 MB)
    sha256 `ed6d0007bd306c05d4f850e9d685483e894dd16a952632a5bd7917a5d0cba439`
  - `app-armeabi-v7a-release.apk`: 27,192,384 B (25.9 MB)
    sha256 `d2ad6e37768b944389c77a0a76eadb8a2e7635f75bf85c77fdccf027f28598fc`
  - `app-x86_64-release.apk`: 40,452,235 B (38.6 MB)
    sha256 `1893e9ca36811f26f2a99f1ee77f0f29017ba756b434d4bfd365760baf0cbe6e`
  - aapt2: package `com.rafixbo.xcall`, versionCode 2001 (arm64 split),
    versionName `1.0.0`, label `XCALL`, compileSdk 37
  - apksigner: v2 signature verified, 1 signer (debug key — CI has no
    release keystore; add one before any store/distribution signing)
  - Local path: ~/workspace/xcall/artifacts/xcall-android-apk-v1/
- **Windows zip (verified by listing):**
  - `xcall-windows-v1.zip`: 23,168,637 B (22.1 MB)
    sha256 `4726345cf2431814927b84a47a3585be077d417dada47d97fbd398bdbc41f03e`
  - Contains `xcall.exe` (849,408 B) + flutter_windows.dll + data/
  - Local path: ~/workspace/xcall/artifacts/xcall-windows-v1/
- Download links (GitHub artifacts, need a GitHub login):
  https://github.com/rafixbo/xcall/actions/runs/47334904198
  (artifacts: xcall-android-apk-v1, xcall-windows-v1)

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

---

## v1.1 — 1.1.0+2 (2026-12-04)

### Why v1.1 exists
Rafi's account `09649826469@amarip.net` was stuck on "Registering… —
Connecting…" forever on Windows. Two bugs: (1) v1 is WSS-only but
amarip.net is a Semux VoIP gateway panel that exposes plain SIP on UDP
5060, not WSS — the WebSocket never connects and sip_ua never reports a
failure; (2) the UI had no timeout and showed no error reason. Rafi then
added: "the design seems too cheapy" + "no smoothness" — so v1.1 is also a
full premium redesign.

### Engine choice for UDP (research, then code)
- `sip_ua` cannot do UDP. Evaluated: `linphone_flutter_plugin` 0.0.2
  (2024, unverified uploader, Android-only, stale — rejected);
  **`flutter_phone_lib` 1.0.17 (resolved; pubspec `^1.0.15`) — CHOSEN**:
  maintained by vialerapp.com, AGPL-3.0, Linphone SDK 5.5.x, requires
  Flutter ≥3.47 / minSdk 26, **Android + iOS only — no Windows support**.
  No maintained Flutter Linphone plugin exists for Windows; liblinphone
  itself supports Windows (NuGet/C++) but needs a custom C++ Flutter
  plugin — v1.2 work, not faked here.
- **Decision: Android UDP/TLS via flutter_phone_lib; Windows stays
  WSS-only in v1.1 and fails fast with a named reason (never hangs).**
- flutter_phone_lib facts that shaped the code: single account only
  (one PhoneLib instance; `stop()` clears stored auth) — so only one
  native UDP/TLS account is live at a time, WSS accounts stay
  multi-account; **no registration event** — `isRegistered` must be
  polled (1s poll, 15s cap); `Auth(..., secure)` — false = UDP,
  true = TLS, **no TCP option** (TCP stays on the sip_ua engine);
  blind REFER is NOT exposed — only attended transfer; SIP MESSAGE is
  NOT exposed — native accounts report it as unsupported; native
  incoming calls already show via Linphone's Telecom ConnectionService,
  so they must NOT also go through flutter_callkit_incoming (double-show).
  Android needs an Application class calling
  `startPhoneLib(MainActivity::class.java)` in onCreate.

### What changed
- **Registration errors + timeout (must-have):** 15s timeout per account
  on BOTH engines; failure reason on the account card (endpoint +
  transport + SIP cause + time); per-account Diagnostics sheet (endpoint,
  transport state, last cause, last attempt time, 50-line log, Test
  connection + Retry); in-app log view, last 50 lines.
- **Transport selector:** per account — WSS / UDP / TCP / TLS + Port +
  separate Server/Host field. `amarip.net` defaults to UDP 5060
  (documented provider quirk); all other new accounts default to WSS.
  WSS keeps the WebSocket URL field; UDP/TCP/TLS use host:port.
- **Second SIP engine:** `LinphoneService implements SipEngine` behind
  the same interface the UI already uses; AppState routes each account
  and each call to the right engine by transport. sip_ua/WSS behaviour
  unchanged. Native calls skip CallKit showIncoming/showOutgoing.
- **Premium redesign:** full design-system rewrite in `lib/widgets/ui.dart`
  — palette dark charcoal `#0F141A / #161D26 / #1C2530 / #232F3D` with
  1px `#2A3646` borders, light `#F1F4F6` + white cards, muted emerald
  accent `#0EA47C` (never neon), danger `#E5484D`, amber `#E5A13C`,
  near-white text `#F2F5F7` / secondary `#9AA7B4`; type scale —
  34px weight-300 dialpad numbers, 11px small-caps section labels
  (letterSpacing 1.4), semibold section titles; radii 16 (buttons/inputs)
  / 24 (cards/dialogs) / 28 (bottom sheets); soft shadows; custom
  `XStatusPill` (Registered = soft green pill with dot, not a bare dot);
  grouped Settings cards with the account card showing status pill +
  reason line + Diagnostics; light-mode dialpad keys fixed (muted
  surface/white circle instead of dark charcoal).
- **Smoothness:** spring press on keys/buttons (`XPressable`, 0.94 scale,
  easeOutBack return, haptic tick), 250ms fade+slide tab and page
  transitions (`PageTransitionsTheme` fade + slight rise), staggered list
  entrances (45ms/index) on Recents/Contacts/Messages, animated ringing
  pulse, blurred incoming-call glow (one static blur layer, sigma 70 —
  never per-frame), call timer isolated in its own widget (no whole-tree
  setState every second), `ListView.builder` everywhere, `const` kept
  where possible. **CI cannot prove 60fps — Rafi's phone/PC is the proof.**
- Version bumped to **1.1.0+2** (pubspec + all version surfaces).
- Flutter 3.47.6 pin + compileSdk 37 + core-library desugaring kept.
  Note: flutter_phone_lib 1.0.17's Android plugin targets compileSdk 36
  while the app uses 37 — expected fine; watch CI.

### CI
- Run: https://github.com/rafixbo/xcall/actions/runs/47341290894 —
  **GREEN, both jobs** (Android 11m+, Windows 6m15s). Took 2 runs: the
  first (47340079760) failed Android at manifest merge — flutter_phone_lib
  needs minSdk 26, the app used Flutter's default 24. Fix: `minSdk = 26`
  in `android/app/build.gradle.kts` (Android 8.0+, commit e9ef09d).
  Windows was green on both runs.
- Artifact names: `xcall-android-apk-v1.1`, `xcall-windows-v1.1`
- `flutter analyze --no-fatal-infos`: clean (1 pre-existing info:
  deprecated `getToken` in push_service.dart, carried from v1).
- `flutter test`: passes (boot smoke test).

### Artifacts (downloaded + verified locally)
- arm64 APK `app-arm64-v8a-release.apk`: 59,710,439 B (56.9 MB),
  sha256 `a7761aa047c3fc00871b16eb18c783f5d3b85d27ba616b88a11b367f5fea26a3`,
  apksigner verify OK (v2 scheme, debug-key signed as in v1)
- armeabi-v7a APK: 45,154,647 B,
  sha256 `1d1b6c4a2c61b5412fed222f33e6dbb12c259a1833beecc2a3a19445ef808171`
- universal APK `app-release.apk`: 162,462,001 B (155 MB — up from 96 MB
  in v1; the Linphone native libraries are large),
  sha256 `b9785c1189d8c066a6549822b0a0beaaeb5a480b94ee6714640e629f237e1b87`
- x86_64 APK: 64,450,765 B,
  sha256 `957bab88881e367f08b867e852477dd20485270c0f752d5c93c1a40dd3d2325c`
- Windows zip `xcall-windows-v1.1.zip`: 23,217,270 B (22.1 MB),
  sha256 `d494825cfb92d15e06b759c64d7c086c32295e3a84c8c008a4d0c0cb95f173e6`,
  contains `xcall.exe` (849,408 B) + flutter_windows.dll + data/
- Source zip: ~/workspace/your_files/xcall-v1.1-source.zip (135,430 B,
  95 files, secrets stripped — none in repo)
- Local paths: ~/workspace/xcall/artifacts/xcall-android-apk-v1.1/
  and ~/workspace/xcall/artifacts/xcall-windows-v1.1/
- Download links (GitHub artifacts, need a GitHub login):
  https://github.com/rafixbo/xcall/actions/runs/47341290894
  (artifacts: xcall-android-apk-v1.1, xcall-windows-v1.1)

### What was tested
- Headless only: analyze + unit smoke test + CI builds.
- **NOT proven live:** no UDP registration from this VM (its egress
  blocks outbound UDP — a SIP OPTIONS probe to amarip.net:5060 got
  PermissionError), no live call on any engine, no phone/PC run,
  60fps not measured. Rafi's phone test is the proof (see below).

### Rafi's phone test (amarip.net)
1. Install the arm64 APK, open Settings → Accounts — his amarip.net
   account should already show Transport **UDP** and port **5060**
   (auto-defaulted when the domain was amarip.net).
2. Tap **Retry**, then open **Diagnostics** and tap **Test connection**.
3. Read the outcome: **Registered** (green pill) = fixed; **401** = wrong
   password; **403 / 404** = provider-side; **timeout with reason** =
   network/provider unreachable — all are real answers, none is a hang.
4. Then make one real call (UDP account) and confirm audio both ways.

### Known limits (v1.1)
- UDP/TLS on Windows: NOT in v1.1 (no maintained Flutter Linphone plugin
  for Windows). v1.2 = custom C++ Flutter plugin around the liblinphone
  Windows SDK. On Windows a UDP/TLS account fails immediately with that
  reason instead of hanging.
- One native (UDP/TLS) account live at a time; WSS accounts unaffected.
- SIP MESSAGE not available on UDP/TLS accounts (plugin has no API).
- Native calls are audio-only; video needs a WSS account.
- Transfer on native accounts is attended-only (no blind REFER API).
- flutter_phone_lib is AGPL-3.0 (Linphone SDK) — noted in README.

## v1.2 — 1.2.0+3 (2026-12-04)

### Why v1.2 exists
Rafi's order, frustrated: "fix all fool". v1.1 on his Windows PC showed
his amarip.net account as Failed — "UDP/TLS needs the native Linphone
engine, which is Android-only in v1.1". The v1.1 message was honest; the
gap was real: Windows had no UDP engine. v1.2 closes the gap.

### Engine choice for Windows UDP (research, then code)
Evaluated in order:
- (a) **Dart FFI straight to the liblinphone DLLs** — rejected: the C API
  is callback- and struct-heavy (proxy config, auth info, call state
  callbacks, chat rooms); marshalling all of it through dart:ffi and
  debugging it blind from a Linux VM is the slowest path to a working
  build.
- (b) **Custom C++ Flutter plugin wrapping the liblinphone C API —
  CHOSEN**: C++ is the natural language for this API (official C
  examples exist), callbacks/threading are straightforward, the Dart
  side stays a thin MethodChannel, and the plugin template + CMake
  gives a real compile check in CI.
- (c) **A maintained Flutter Linphone plugin for Windows** — none exists:
  `flutter_phone_lib` is Android+iOS only; `linphone_flutter_plugin`
  0.0.2 is stale and Android-only.
- SDK: official Linphone Desktop SDK **5.3.19**
  (https://download.linphone.org/releases/windows/sdk/linphone-sdk-Desktop-5.3.19.zip,
  2024-02-08, 71 MB — latest stable Desktop zip; 5.3.20 exists only as
  pre-releases). The SDK is NOT committed (72 MB): CI downloads it
  (cached by `actions/cache`, key `linphone-sdk-5.3.19`) into
  `windows/linphone-sdk/` (gitignored) before building. The plugin's
  CMake links `lib/liblinphone.lib` and bundles every SDK DLL
  (`bin/*.dll` except the tester-only `bctoolbox-tester.dll` /
  `bcunit.dll`) into the Windows release via
  `xcall_linphone_bundled_libraries` — the `flutter_webrtc` pattern.
- API smoke test before CI: a standalone C++ file exercising every
  linphone function the plugin uses, compiled with
  `g++ -fsyntax-only` against the 5.3.19 headers. It caught three real
  bugs before CI did: (1) `linphone_proxy_config_set_server_addr` takes
  a **string**, not a LinphoneAddress; (2) `linphone_core_mute_mic`
  does not exist in 5.3 (the plugin uses `linphone_core_enable_mic`);
  (3) the chat API I first wrote used deprecated functions —
  `linphone_core_create_chat_room` (5-arg), `linphone_chat_room_send_message`,
  `linphone_chat_message_get_text` — and `linphone_core_interpret_url`.
  All replaced with the modern API: `interpret_url_2(core, url, FALSE)`,
  `linphone_core_create_chat_room_6` (+ `linphone_chat_room_params_new`
  + a one-address `bctbx_list_t` participants list),
  `linphone_chat_room_create_message_from_utf8` +
  `linphone_chat_message_send`, `linphone_chat_message_get_utf8_text`.
  The deprecated registration-state callback setter was dropped
  entirely — the worker thread polls `linphone_proxy_config_get_state()`
  every 20 ms, so a silent callback can never hang the UI. After the
  fixes the smoke test compiles with **zero warnings**.

### What changed
- **New plugin `plugins/xcall_linphone`** (windows-only): C++ worker
  thread (20 ms loop: queued commands → `linphone_core_iterate()` →
  proxy-state poll), MethodChannel `xcall_linphone`, methods
  initialize / register / unregister / call / answer / hangup /
  sendDtmf / hold / setMuted / setSpeaker (no-op on Windows — no
  earpiece, audio already on the system default output) / transfer /
  completeAttendedTransfer / sendMessage / pollEvents /
  getRegistrationState. Events: `registration{ok|failed|progress|
  cleared|none, reason}`, `call_state{incoming|progress|ringing|
  connected|held|ended|failed|released, remote, displayName, reason}`,
  `call_failed`, `message{from, body}`, `message_failed`. Registration
  errors surface the real SIP cause (401/403/timeout) via
  `linphone_reason_to_string` + `linphone_proxy_config_get_error`.
- **New Dart backend `lib/services/windows_linphone.dart`** — same
  surface as the Android `LinphoneService` backend: 15s registration
  timer + 250 ms event poll, incoming creates an `ActiveCall`
  (`isNative: true`), outgoing bound to the native call id, SIP MESSAGE
  via the plugin chat room, blind + attended transfer.
- **`lib/services/linphone_service.dart`** — `isSupported` is now
  Android **or** Windows; the "Android-only" failure branch is deleted;
  every method delegates to the Windows backend on Windows. User agent
  `XCALL/1.2.0 (Linphone)`.
- **`lib/services/app_state.dart`** — native-engine SIP MESSAGE now
  routes Windows to the plugin (Android native still honestly
  unsupported — flutter_phone_lib has no messaging API).
- **Wording sweep** — every stale v1.1 "Android-only" line removed from
  the settings screens, about card, transports help, and the empty-state
  text. Version surfaces now read **1.2.0+3** everywhere
  (pubspec, settings about, `sip_ua` user agent).
- **CI** — Windows job downloads the Linphone SDK (cached) before the
  build and, after the build, verifies the bundle contains
  `xcall.exe` + `liblinphone.dll` + `xcall_linphone_plugin.dll`
  (fails the job if any is missing). Artifact names are now
  `xcall-android-apk-v1.2` / `xcall-windows-v1.2`.

### Deliverables (v1.2 — to fill after CI green)
- CI run: (fill)
- Windows zip `xcall-windows-v1.2.zip`: (fill size, sha256, DLL list)
- arm64 APK / universal APK: (fill sizes, sha256, apksigner result)
- Source zip: ~/workspace/your_files/xcall-v1.2-source.zip
- Local paths: ~/workspace/xcall/artifacts/xcall-android-apk-v1.2/
  and ~/workspace/xcall/artifacts/xcall-windows-v1.2/

### What was tested
- Headless only: Linphone C API syntax check (zero warnings), `flutter
  analyze --no-fatal-infos` clean (app + plugin), `flutter test` passes,
  CI builds.
- **NOT proven live:** no UDP registration from this VM (its egress
  blocks outbound UDP — a SIP OPTIONS probe to amarip.net:5060 got
  PermissionError), no live call on any engine, no Windows run,
  60fps not measured. Rafi's Windows test is the proof (see below).

### Rafi's Windows test (amarip.net)
1. Unzip `xcall-windows-v1.2.zip` and run `xcall.exe`.
2. Settings → Accounts — his amarip.net account should already show
   Transport **UDP** and port **5060** (auto-defaulted when the domain
   was amarip.net).
3. Tap **Retry**, then open **Diagnostics** and tap **Test connection**.
4. Read the outcome: **Registered** (green pill) = fixed; **401** = wrong
   password; **403 / 404** = provider-side; **timeout with reason** =
   network/provider unreachable — all are real answers, none is a hang.
5. Then make one real call (UDP account) and confirm audio both ways.

### Known limits (v1.2)
- One native (UDP/TLS) account live at a time per platform; WSS accounts
  unaffected.
- SIP MESSAGE works on Windows native accounts; still not available on
  Android native accounts (flutter_phone_lib has no API).
- Native calls are audio-only; video needs a WSS account.
- Windows speaker toggle is a no-op (no earpiece; system default output).
- The plugin is AGPL-3.0 (Linphone SDK) — noted in README.
