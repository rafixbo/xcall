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

### Deliverables (v1.2 — CI GREEN 2026-12-04)
- CI run: **47381164778** (commit `ab039c2`), Android APK success +
  Windows release success. https://github.com/rafixbo/xcall/actions/runs/47381164778
- Windows zip `xcall-windows-v1.2.zip`: **38,370,749 B**,
  sha256 `4cdf802233364a1762d3ceacf685cb76308b1602f22a9ea53060e92c754bf27a`.
  Verified locally: `xcall.exe` present; 45 DLLs including
  `liblinphone.dll` (15,685,632 B, x64), `bctoolbox.dll`,
  `belle-sip.dll`, `xcall_linphone_plugin.dll` (150,016 B);
  no `api-ms-win-*` DLLs (excluded — OS components).
- arm64 APK `app-arm64-v8a-release.apk`: **59,710,515 B**,
  sha256 `e34d90e829c3be26845d32834efcf5640f6f50601abcf367ee252755facff529`.
  Universal APK `app-release.apk`: **162,593,153 B**,
  sha256 `c942ecf9d59c1b42660b92f1151b4782341ce9ed828d4ab85bcb2688a4a01542`.
  (Also built: armeabi-v7a 45,220,263 B, x86_64 64,516,377 B.)
  apksigner verify: both arm64 and universal **Verifies** (v2 scheme;
  debug-key signed — CI has no release keystore, as in v1/v1.1).
- Source zip: ~/workspace/your_files/xcall-v1.2-source.zip — **189,056 B**,
  sha256 `ea22bb44b54f4decaaaad5dbdc6ad9a96c4c9940d054fffddd64f49c16c04445`
  (`git archive` of HEAD `ab039c2`, tracked files only; secret scan clean).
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

### Error sweep (Rafi: "ar onek error ache") — 24 screens-audit defects + 6 service findings, all fixed in commit 5990213
- Audit method: two read-only code-review audits (screens/UI + services)
  over every screen/flow on both platforms, verified in code before
  fixing. Rafi sent no screenshots or error texts, so this sweep is
  code-review + static analysis only — anything he sees that is not
  listed here is still unexamined.
- **Fixed, screens audit (24):**
  - A1 Settings crash on short/empty FCM token (substring guard).
  - A2 Settings/Account Editor crash on imported dropdown values outside
    the lists (autoAnswerDelay/codec/transport validation + fallbacks).
  - A3 Diagnostics crash if dismissed during Test connection (now
    ListenableBuilder on AppState; sheet live-updates, no setState
    after dispose).
  - A4 fromJson hard casts crash on wrong JSON types (defensive
    _asInt/_asBool/_asString parsing everywhere).
  - A5 Recents export had no error handling (try/catch + SnackBar).
  - B1 Startup spinner had no timeout/error (15s "Still loading…" +
    Retry re-running init()).
  - B2 Ended/failed call reason never visible (call kept on screen 3.5s).
  - B3 Imported backup never registered (import now starts registration
    for accounts with a stored password).
  - B4 Video call showed no timer/status ("Connecting video…" state).
  - B5 Remote video black box on renderer failure (error tile + Retry).
  - B6 Same person, different number format = duplicate threads
    (canonicalNumber: 880… → 0…).
  - B7 Lists blank up to ~1s (stagger capped at 8 × 45ms).
  - C1 "Call" from a conversation silently did nothing on failure
    (error SnackBar, pop only on success).
  - C2 Incoming-call "Message" button never messaged (now opens the
    conversation after declining).
  - C3 In-call "Video" was a dead button with a SnackBar (now disabled
    with an honest explanation).
  - C4 "Merge" looked disabled but was still tappable (disabled taps now
    show the reason; merge needs a server bridge — v2).
  - C5 Record SnackBar inverted (wasRecording captured before the await).
  - C6 Windows mic/speaker picker picked nothing (onTap applies via
    Helper.selectAudioInput/Output + saves + checkmark).
  - C7 Recordings list was dead (tap → Copy path / Delete sheet).
  - C8 Add-contact Save silently did nothing on empty fields (SnackBar).
  - C9 Delete contact had no confirmation (confirm dialog added).
  - C10 "Load phone contacts" was dead/misleading on Windows (hidden on
    Windows; permission-denied message on mobile).
  - C11 Recents export gave an unopenable path (SnackBarAction "Copy
    path").
  - C12 Blind transfer with empty number silently did nothing
    (validation + guards).
  - C13 Failed message could not be retried (tap → Retry / Delete sheet).
  - C14 "Complete transfer" appeared whenever any call was held (now
    only while transferInProgress).
  - D1 DND banner overflow on narrow phones (Expanded).
  - D2 Top account chip overflow (Flexible + ellipsis).
  - D3 Account picker sheet overflow with many accounts (scrollable).
  - D4 Call screens overflow on short/landscape windows (scrollable
    min-height layout).
  - D5 Stale "Android only" transport labels (now "native Linphone").
  - D6 Transport switch left stale ports (defaultPortFor on every
    transition).
  - D7 "Missed (N)" count disagreed with the Missed list (counts all).
  - D8 WSS endpoint ignored the custom server host (uses effectiveHost).
    The audit's TCP-label claim was checked and is WRONG: sip_ua TCP is
    a raw TCP transport, so the label stays.
  - D9 Port field accepted impossible values (1–65535 validation).
  - D10 Presence always "Unknown" with a permanent grey dot (text + dot
    removed; presence needs server BLF — v2).
  - D11 List tiles flush against the screen edge (16px padding).
  - SlideToAnswer clamp threw on tracks narrower than 72px (maxDx ≥ 0).
- **Fixed, service layer (6):**
  - S1 sip_ua outgoing calls stranded the UI on "Calling…" forever
    (provisional ↔ real sip-id mapping; real leg no longer hidden in
    held calls; attended-transfer leg no longer wiped).
  - S2 One corrupt stored key aborted loading of ALL settings
    (per-key try/catch).
  - S3 testConnection/reregister threw StateError if the account was
    deleted (firstOrNull guards).
  - S4 dial() exception propagated uncaught (try/catch → error string).
  - S6 RegistrationStateEnum.NONE (emitted at helper init) flipped the
    pill to "Unknown" (ignored).
- **Android reg button ("Phone a reg button ei kaj kore na") — root
  causes found in code + flutter_phone_lib 1.0.17 source:**
  - The 15s watchdog was armed only AFTER `await _lib.start(...)`
    returned — a hanging start left "Registering…" forever with no
    timeout. Fixed in BOTH native backends (Android + Windows): the
    watchdog is armed BEFORE the hangable awaits.
  - Retry did not stop the previous native session for the same account,
    so a failed core was re-used. Fixed: clean stop-first re-register
    (unless a native call is live).
  - Concurrent Retry taps could start parallel engine attempts
    (per-account in-flight guards in both backends + AppState).
  - reregister/test/add-account could throw out of fire-and-forget call
    sites → silent death, button looks dead. All made total
    (try/catch → Failed state + reason + Diagnostics log line).
  - _writePassword swallowed secure-storage failures — a failed store
    made every registration say "No password saved" and Retry look
    dead. Now returns bool with read-back verification; save failures
    surface at save time.
  - Tap itself verified live: the inner _AccountAction InkWell wins
    over the outer card InkWell; XCallApplication calls
    startPhoneLib in onCreate and is registered in the manifest.
  - If the account/password only exists on Windows, the app now says
    so plainly: "No password saved on this device — edit the account
    and enter its password. Accounts and passwords do not sync between
    phone and PC."
  - **Rafi's Android test:** Settings → amarip.net card → Retry → pill
    must flip to "Registering…" immediately, then within 15s show
    Registered, or Failed with a reason (401 = wrong password;
    "No password saved on this device" = re-enter the password on the
    phone). If it still does nothing, report exactly what the
    pill/reason shows.
- **Windows CI fix (commit 5990213):** run 47350055696 failed compiling
  the plugin — winsock.h (pulled by windows.h) vs winsock2.h (pulled by
  belle-sip) struct redefinitions (C2011/C2220). Fixed with
  WIN32_LEAN_AND_MEAN + NOMINMAX compile definitions on the plugin
  target in plugins/xcall_linphone/windows/CMakeLists.txt. The SDK
  download retry (commit 24777bd) worked: attempt 1 succeeded this run.
- **Windows CI fix (commit 875673b):** run 47352912783 failed on MSVC
  C4996 (`snprintf` flagged deprecated, /WX → C2220). Fixed with
  _CRT_SECURE_NO_WARNINGS (the call is bounds-checked).
- **Windows CI — the 32-bit SDK (commit 2c9e2a0):** run 47355104133
  linked nothing — 53x LNK2019, all `__imp_linphone_*` /
  `__imp_bctbx_*`. Root cause, PROVEN by inspecting the SDK locally
  (PE machine type + archive symbol table): the official Desktop SDK
  zip `linphone-sdk-Desktop-5.3.19.zip` is **32-bit only** (i386
  `.lib`/`.dll`, symbols with the 32-bit leading underscore, e.g.
  `__imp__linphone_call_ref`). Flutter Windows builds are x64-only, so
  no 32-bit `.lib` can ever link. There is no x64 Desktop SDK zip.
  Checked and rejected: the `LinphoneSDK` NuGet package (5.1.74-pre.1)
  has NO C headers at all and its only x64 binaries are UWP builds
  (`lib/uap10.0/x64/`, Store app container — not linkable into a
  desktop app); MSYS2 has no linphone/pjsip package; the 5.3.4 app
  installer is NSIS and the Linux 7z build cannot extract it (the
  Windows 7z build / silent install is the CI path instead).
  **Fix:** CI assembles an x64 SDK from two official sources — headers
  from the 5.3.19 SDK zip (`include/` only; its `lib/`+`bin/` are
  32-bit and are NOT used) and x64 DLLs from the Linphone 5.3.4 desktop
  app installer (`Linphone-5.3.4-win64.exe`, same 5.3.x era as the
  headers — minimal version skew), extracted with 7z with a silent-install
  (`/S /D=`) fallback. MSVC import libs are generated in CI from the DLL
  exports (`dumpbin /exports` → `.def` → `lib /machine:x64`), since the
  app ships no `.lib` files; the DLL dependency closure is walked with
  `dumpbin /dependents` and copied. The plugin CMake now also links
  `bctoolbox.lib` (the plugin calls `bctbx_list_append/free`). Verified
  locally that the 32-bit DLL exports all 52 C functions the plugin
  uses (7,991 exports), so the same-source x64 DLL will too; CI asserts
  the x64 machine type + key exports before generating the libs.
  The old cache key `linphone-sdk-5.3.19` is replaced by
  `linphone-x64-5.3.4`. PJSIP-via-vcpkg remains the fallback if the
  installer route fails in CI.
- **Windows CI — empty import libs (commit e0684f8):** run 47361240483
  got FURTHER — 7z extraction worked on the runner, the DLL is x64
  (15.7 MB), 47 DLLs bundled — but the `.def` parsing matched **0
  exports**, so `lib.exe` wrote 1.5 KB empty `.lib` files and linking
  failed with the same 53 LNK2019s. The regex itself is sound (verified
  locally against real dumpbin-style lines); the `foreach + -match`
  form silently matched nothing in that script, while `Select-String`
  on the same dumpbin output works (the export checks and the
  `/dependents` walk already use it). Fix: parse exports with
  `Select-String`, fail if <100 names are found, verify the generated
  `.lib` contains a known `__imp_` symbol, bump the cache key to
  `linphone-x64-5.3.4-v2` (the old key had cached the empty libs), and
  require a >100 KB `liblinphone.lib` for a cache hit.
- **Windows CI — dumpbin text parsing abandoned (next commit):** run
  47364547554 ALSO parsed 0 exports, this time with `Select-String`
  and the same regex — so the failure is not the PowerShell form, the
  `dumpbin /exports` text format itself does not match the assumed
  `ordinal hint RVA name` layout for this DLL (the substring checks
  prove the names ARE in the output). Fix: abandon dumpbin text
  parsing entirely. New helper
  `plugins/xcall_linphone/windows/gen_import_lib.py` reads the PE
  export table directly and writes the `.def` file; validated locally
  against the 32-bit SDK DLL (3,590 C exports for liblinphone incl.
  all key functions, 373 for bctoolbox). The CI fetch step is now
  idempotent — headers/DLLs fetched only when missing, import libs
  (re)generated whenever missing or too small — so a cache holding
  good DLLs but empty `.lib`s heals itself without re-downloading.
- **Windows CI — lib.exe diagnosis (commit 6778c6e):** run 47367806295
  proved the Python parser works in CI (3,972 C exports from the x64
  DLL) but the generated `.lib` failed the `__imp_` probe — and
  `lib.exe`'s output had been swallowed by `| Out-Null` with no
  `$LASTEXITCODE` check, so the cause was invisible (a failed lib.exe
  can leave a `.lib` file behind, which passed the existence check).
  Fix: `.def` now written with CRLF + deduped names, lib.exe output
  shown in the log, its exit code checked immediately, `.lib` size
  logged and required >10 KB, `__imp_` symbol count logged before the
  probe check.
- **Windows CI — the dumpbin probe was the bug (commit ed4d7d0):** run
  47370081868 proved lib.exe produces a real 1,266,682-byte import
  lib for 3,972 exports, yet `dumpbin /symbols` reported 0 `__imp_`
  symbols for it — the probe is broken, not the lib. Dropped it; the
  size check (>500 KB liblinphone, >50 KB bctoolbox) plus the real
  link step are the verification (a bad `.lib` fails the build with
  LNK2019).
- **Windows CI — INSTALL target fails, cause hidden (run 47372637475):**
  with the probe dropped, the import libs verified (1,266,682 bytes)
  and the build compiled + linked all the way to the CMake INSTALL
  target — then `cmake -DBUILD_TYPE=Release -P cmake_install.cmake`
  exited 1 (MSB3073). `flutter build windows` hides the inner
  cmake/MSBuild error text, so the log names no cause. Next step:
  the workflow now builds with `--verbose` so the cmake_install error
  prints in the log.
- **Windows CI — backslash path breaks cmake_install.cmake (run
  47377477871, fix in plugins/xcall_linphone/windows/CMakeLists.txt):**
  the verbose log named it — `CMake Error at cmake_install.cmake:331`:
  `Syntax error … when parsing string
  D:\a\xcall\xcall\windows\linphone-sdk/bin/api-ms-win-crt-convert-l1-1-0.dll`
  — `Invalid character escape '\a'`. The bundled DLL paths came from
  the `LINPHONE_SDK_DIR` env var (Windows backslashes, workspace
  `D:\a\...`) and `install(FILES ...)` writes them into
  cmake_install.cmake as quoted CMake strings, where `\a` is an
  invalid escape. Configure + compile + link all succeeded (those
  paths go to the .vcxproj, not to CMake code); only INSTALL failed,
  once per DLL (30+ identical errors). Fix: `file(TO_CMAKE_PATH
  "${LINPHONE_SDK_DIR}" LINPHONE_SDK_DIR)` right after the SDK
  resolution, so every derived path uses forward slashes. Also
  excluded the 11 `api-ms-win-crt-*` DLLs from the bundle — they are
  Universal CRT API-set stubs, part of Windows 10+ itself (the loader
  resolves them from System32); the MSVC runtime DLLs (msvcp140,
  vcruntime140[_1]) stay bundled. Bundle is now 36 DLLs.
- **Services audit, reconciled (second audit agent, report arrived
  after commit 5990213 — its findings were checked against the
  post-sweep code; already-fixed items were NOT re-fixed):**
  - Already fixed by 5990213, confirmed in code: C1 (firstWhere
    guards), F6 (per-key _loadAll), S1 (sip_ua provisional mapping),
    S9 (watchdog armed before the hangable awaits, both backends).
  - **Fixed in this commit (services-audit round 2):**
    - S2 Windows End/Decline never cleared the call screen (hangup
      removed the call from _byId before the `ended` event; now the
      event removes it, with a 3 s fallback that ends the UI object).
    - S3 App start with 2+ native accounts left all but the last on
      "Registering…" forever (init + import now start only the first
      native account; the rest stand by with the reason on the card).
    - S4 Windows 15 s timeout reported Failed but never stopped the
      attempt (now marks failed, cancels the poll, unregisters the
      core; a late `ok` is ignored). Android watchdog likewise stops
      the poll and a `_regTimedOut` flag blocks a late Registered.
    - S5 Stopping/deleting one account cancelled another account's
      registration timer (both backends now cancel only when the id
      is the live one).
    - S6 Windows ignored accountId in native events — a stale event
      for account A could fail account B (events with a mismatched
      accountId are now dropped).
    - S7 Android outgoing-call setup failure after OutgoingCallStarted
      was dropped, and CallEnded with an empty state was dropped
      (both now fall back to the single live outgoing call / the
      provisional).
    - S8 A WSS account with "register on startup" off could never be
      tested or re-registered (startAccount takes forceRegister;
      testConnection + Retry pass it).
    - S10 CallKit events acted on whatever call was current, ignoring
      the event's id (now ignored when the id names another call;
      Timeout's bare `id` field is also read).
    - C2 `try { unawaited(...) } catch` around channel calls caught
      nothing (all call-control methods are now `Future<bool>` and
      await the native call inside try/catch).
    - C3 sip_ua hangup/mute/hold/DTMF/transfer/makeCall threw into
      the UI (all guarded; makeCall returns null on throw).
    - C4 One malformed native event killed a whole 250 ms poll batch
      (per-event try/catch; callId coerced from int/num/String).
    - F1 TURN credential was hardcoded `''` and no TURN password
      field exists (TURN iceServer omitted when configured, with a
      Diagnostics warning; STUN/direct media still work).
    - F2 Transfer always reported success even when it did nothing
      (blindTransfer/completeAttendedTransfer now return bool; the UI
      shows the failure).
    - F3 SIP MESSAGE stayed "Sent" when delivery failed (new
      onMessageFailed callback flips the matching message to failed).
    - F4 Mute/hold set the UI state optimistically before the native
      call (state now set only on success; AppState logs a
      Diagnostics line on failure).
    - F5 Killed-app incoming-call notification was posted to the
      `xcall_incoming` channel, which was never created (channel now
      created in _initLocal).
    - F7 testConnection could return an empty string (empty reason now
      falls back to "Registration failed — see Diagnostics…").
    - F8 Video calls were silently downgraded to audio on native
      engines (dial now refuses video on UDP/TLS accounts with the
      reason).
    - F9 Push incoming ignored callId, overwrote a live call, ignored
      DND/blocked (blocked/DND gates applied; a live call is never
      replaced).
    - F10 A second incoming call orphaned the first (new one is now
      busy-signalled while any call is live).
    - F11 A restored held call was never unheld (restored call is
      unheld via its engine + re-announced to CallKit).
    - F12 Second leg of add-call / attended transfer went out on the
      active account, not the first call's account (dial takes an
      optional account; both legs must share an account or the
      transfer refuses).
    - F13 Android native core was never really stopped (event
      subscription cancelled + `_libStopped` flag on stop; the PhoneLib
      Dart singleton is KEPT — its constructor throws on a second
      instance, so a later start re-subscribes and re-starts it
      instead of re-initialising. flutter_phone_lib exposes no
      answer-by-uuid, so answerCall still answers the core's current
      call — single-call assumption on Android native).
    - F14 sip_ua 15 s timeout left the helper running so state flapped
      (timeout now stops the helper and marks the session dead; late
      REGISTERED events are ignored).
    - F15 Android registration poll could overlap itself and reported
      for a stopped account (isPolling flag + active-account check
      after the await).
    - R1 Windows call/message/transfer used the STARTED account's
      domain, never the account asked for (now refused with a
      Diagnostics reason when the id is not the live native account).
    - R3 Attended transfer picked legs arbitrarily from _byId (legs
      are now passed explicitly from AppState).
  - Not fixed (out of scope for v1.2, noted): CallKit showOutgoing
    30 s timeout on a long ring; demo-dial Timer / push onMessage
    subscription never cancelled (harmless in practice); onNewReinvite
    accepts re-INVITEs with `{}` (cosmetic).
- **Not reproduced:** nothing from Rafi's side arrived (no screenshots,
  no exact error texts), so there is no "could not reproduce" list from
  live reports — every defect above was found in code review and fixed
  there. If his screenshots show something else, it is a new item.
