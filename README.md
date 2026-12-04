# XCALL — SIP Softphone for Android & Windows

**XCALL** is a beautiful, Groundwire/PortSIP-style SIP softphone built with Flutter.
One codebase, two targets: **Android (APK)** and **Windows (desktop)**.
Multi-account, incoming calls with native CallKit on mobile, dialpad, recents,
contacts, SIP messaging, voicemail (MWI), transfer, call waiting, DND,
auto-answer, push scaffolding, demo mode — and a dark-first emerald UI.

> **Developer:** Nohin Tafsir Rafi / @rafixb · **Version:** 1.1.0+2

## What you need (honest requirements)

XCALL has **two SIP engines**:

- **WebSocket engine (`sip_ua`)** — SIP over WebSocket (WSS), all platforms.
  Your PBX / provider must expose a WebSocket endpoint, e.g.
  `wss://pbx.example.com:8089/ws`. Works with Asterisk (enable `http.conf` +
  a `wss` PJSIP transport), FreePBX, FreeSWITCH, 3CX, Kamailio, OpenSIPS.
- **Native engine (Linphone, `flutter_phone_lib`)** — raw SIP over **UDP /
  TLS**, **Android only in v1.1**. For plain SIP gateways with no WSS
  endpoint — e.g. **amarip.net (Semux gateway, UDP 5060)**. Only one
  UDP/TLS account can be live at a time; WSS accounts are unaffected and
  stay multi-account.

Without a WSS endpoint **and** without the Android app, XCALL cannot
register — that is a stack limit, not a bug. On Windows a UDP/TLS account
now fails fast with a clear reason instead of hanging on "Registering…"
(see Diagnostics below).

## Quick start

1. Install the APK (Android) or unzip + run `xcall.exe` (Windows).
2. **Settings → Add SIP account** and fill in:
   - Display name (e.g. `Rafi`)
   - SIP user / extension (e.g. `1001`)
   - Password (stored in secure storage — Keystore / Keychain / Windows DPAPI)
   - Domain / host (e.g. `pbx.example.com`)
   - SIP server host — only if it differs from the domain
   - Port (5060 UDP, 5061 TLS, 8089 WSS)
   - **Transport**: WSS (default, everywhere), UDP (Android, plain gateways),
     TCP, TLS (Android, encrypted SIP)
   - WebSocket URL (WSS only) — leave blank to auto-derive
     `wss://<domain>:8089/ws`
   - STUN server, voicemail number (optional)
3. Tap **Save & register**. A green pill means registered. If it fails, the
   account card shows the real reason — tap **Diagnostics** for the exact
   endpoint tried, the transport state, the last SIP cause, a log, and a
   **Test connection** button. Registration never hangs: both engines fail
   after 15s with a reason.

**No server yet?** Turn on **Demo mode** (Settings → Demo mode). It simulates
an incoming call in 5 seconds, plus fake contacts/recents, an incoming SMS and
a push-simulated call — so every screen can be seen with no server at all.
Demo is clearly labelled in the UI.

## Features

- **Multi-account, simultaneous registration (WSS)** — add/edit/delete accounts;
  every WSS account registers on its own WebSocket. Per-call account picker on
  the dialpad. Passwords in `flutter_secure_storage`, never in backups/QR.
- **Transports per account** — WSS / UDP / TCP / TLS + port + separate server
  host. UDP/TLS run on the native Linphone engine (Android only, one live
  native account at a time). `amarip.net` defaults to UDP 5060.
- **Registration that cannot hang** — 15s timeout on both engines, the real
  failure reason on the account card, and a per-account **Diagnostics**
  sheet (endpoint tried, transport state, last SIP cause, last attempt time,
  50-line log, **Test connection** + Retry buttons).
- **Dialpad** — animated keys, long-press `0` for `+`, paste, SIP-URI dialling
  (`user@domain`), recent suggestions, speed-dial favourites.
- **Calls** — mute, speaker, DTMF keypad, hold/resume, blind + attended
  transfer, add call / call waiting with swap, video calling (audio-first),
  call timer, loud state machine (calling → ringing → connected → ended).
- **Incoming calls** — native CallKit screen on Android/iOS
  (`flutter_callkit_incoming`) + in-app full-screen incoming screen with
  ringing pulse and **slide-to-answer**. On Windows the in-app screen is the
  only incoming UI (CallKit is mobile-only). Missed-call notifications + badge.
- **Recents** — incoming/outgoing/missed, duration, filter chips, swipe-to-call,
  delete, clear, CSV export.
- **Contacts** — phone contacts (mobile, permission-gated) + in-app contacts
  (Windows), search, favourites / speed dial, tap-to-call/message, block list
  (blocked callers are auto-declined).
- **Messages (SIP MESSAGE)** — threads per peer, send/receive via SIP MESSAGE
  when the account/server supports it, unread badges, sent/failed states.
  Delivery receipts depend on server support. **Carrier SMS is NOT in v1**
  (needs telephony permission + carrier plan) — labelled in-app as v2.
- **Voicemail** — MWI indicator (reads SIP NOTIFY `Messages-Waiting`), unread
  count, dial-voicemail button.
- **Push (client side, v1)** — FCM scaffolding + local notifications + a
  "Test push" button that runs the real CallKit path locally. See *Push* below.
- **Do Not Disturb, auto-answer** (with delay), **call forwarding** numbers
  (stored per account; enforced by the PBX — see note in-app).
- **Audio** — Opus/G.722/PCMU/PCMA/iLBC codec preference, echo cancellation,
  noise suppression, speaker default, STUN/TURN fields, mic/speaker picker
  on Windows.
- **Call recording** — microphone-only in v1 (the other side is captured only
  if on speaker). Full two-way recording needs a native module — v2.
- **Backup / restore / QR share** — JSON backup (passwords **never** included),
  QR code shares server+username only (never the password).
- **Notification centre** — missed calls, voicemail, messages, push.
- **Responsive UI** — bottom nav on phones, side rail on wide screens
  (Windows, width > 700), keyboard support (digits, Enter to call, Esc to end).
- **Dark-first emerald theme** + light mode, animated dialpad, ringing pulse,
  swipe-to-call, slide-to-answer, haptics.
- **Design (v1.1 premium pass)** — layered charcoal surfaces (never pure
  black), one muted deep-emerald accent, soft status pills, small-caps
  section labels, light-weight display numbers, 20–28px radii, grouped
  Settings cards. No garish gradients, no neon. Motion: spring key presses,
  250ms fade+slide tab and page transitions, staggered list entrances,
  animated ringing pulse, blurred incoming-call glow (one static blur layer).

## Feature matrix

| Feature | Android | Windows | Needs server / Firebase | Status |
|---|---|---|---|---|
| SIP register / call (WSS) | ✅ | ✅ | SIP server with WSS | Live |
| SIP register / call (UDP, TLS) | ✅ Linphone | ❌ | Plain SIP gateway (e.g. amarip.net:5060) | **Live on Android in v1.1** |
| SIP register / call (TCP) | ✅ | ✅ | SIP server with TCP | Live (WebSocket engine) |
| Multi-account simultaneous (WSS) | ✅ | ✅ | — | Live |
| Multi-account simultaneous (UDP/TLS) | ⚠️ one live | ❌ | — | One native account at a time |
| Registration timeout + real error | ✅ | ✅ | — | **Live in v1.1 (15s)** |
| Diagnostics (endpoint/cause/log/test) | ✅ | ✅ | — | **Live in v1.1** |
| Incoming call (in-app screen) | ✅ | ✅ | — | Live |
| Incoming call (native CallKit) | ✅ | ❌ mobile-only | — | Live (mobile, WSS calls) |
| Incoming call (native Telecom) | ✅ Linphone | ❌ | — | Live (native UDP/TLS calls) |
| Video calling | ✅ | ✅ | Remote video support | Live (WSS; native calls are audio-only) |
| Blind + attended transfer | ✅ | ✅ | PBX REFER support | Live (native: attended only) |
| Call waiting / swap / hold | ✅ | ✅ | — | Live |
| Conference merge | ❌ | ❌ | Server mixing / bridge | **v2** — no merge API in either engine |
| SIP MESSAGE chats | ✅ WSS | ✅ WSS | Server MESSAGE support | Live (sent/failed only); **not on UDP/TLS accounts** |
| Carrier SMS | ❌ | ❌ | Telephony + carrier plan | **v2** — not faked |
| Voicemail MWI | ✅ | ✅ | Server MWI NOTIFY | Live (dial works regardless) |
| FCM push (foreground) | ✅ | ❌ FCM is mobile-only | Firebase project | Client ready |
| Killed-app push | ⚠️ | ❌ | Firebase project **+ push gateway** | **Needs Rafi** — see Push |
| DND / auto-answer | ✅ | ✅ | — | Live |
| Call forwarding | ⚠️ stored | ⚠️ stored | PBX feature | Stored; enforced by PBX |
| Presence / BLF dots | ❌ | ❌ | Server SUBSCRIBE | **v2** — shows Unknown |
| Call recording | ⚠️ mic-only | ⚠️ mic-only | — | Live, mic-only (labelled) |
| Per-contact ringtone | ⚠️ stored | ⚠️ stored | — | Stored; system ringtone used |
| Demo mode (call/SMS/push) | ✅ | ✅ | — | Live |
| Backup / QR share | ✅ | ✅ | — | Live (no passwords) |

## Push — read this before expecting killed-app calls

v1 ships the **client side**:

- `firebase_messaging` + `flutter_local_notifications` wired in.
- A background FCM handler: a data message
  `{type: "incoming_call", caller_name, caller_number, call_id}` shows the
  native CallKit screen (mobile) / in-app incoming (Windows).
- Push settings screen: status, FCM token + copy, "Test push" button that
  simulates the FCM payload locally so the CallKit flow can be seen.

Killed-app push does **NOT** work out of the box. It needs two things Rafi
must add:

1. **A Firebase project** — create it in Firebase Console, add
   `android/app/google-services.json` (Android) and the iOS plist, and the
   app will show its FCM token in Settings → Push.
2. **A server-side push gateway** — a small service that watches SIP INVITEs
   for this user and sends an FCM data message (the format above) to the
   stored token. Without it, nothing wakes a killed app.

While the app is running (foreground/background), incoming calls arrive over
the live SIP registration + CallKit — no push gateway needed for that.

## Build

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release            # Android
flutter build windows --release        # Windows (on a Windows machine)
```

CI (`.github/workflows/build-apk.yml`) builds both on every push to `main`
and uploads `xcall-android-apk-v1.1` and `xcall-windows-v1.1` artifacts.

## Known limits (v1.1, honest)

- **UDP/TLS on Windows is NOT in v1.1.** No maintained Flutter Linphone
  plugin exists for Windows (`flutter_phone_lib` is Android+iOS only;
  `linphone_flutter_plugin` 0.0.2 is stale, Android-only). A Windows UDP
  engine needs a custom C++ Flutter plugin around the liblinphone Windows
  SDK — that is the v1.2 work, tracked in BUILD_RECORD. On Windows a UDP/TLS
  account fails immediately with that reason instead of hanging.
- Only **one UDP/TLS account** can be live at a time (flutter_phone_lib is
  a single-account singleton). WSS accounts are unaffected.
- SIP MESSAGE is **not available on UDP/TLS accounts** (the Linphone plugin
  exposes no messaging API) — the app says so instead of pretending to send.
- Native (Linphone) calls are **audio-only**; video calls need a WSS account.
- Conference merge is disabled — no merge API in either engine (needs a
  server conference bridge).
- Carrier SMS is not in v1.1.
- Call recording is microphone-only.
- Presence/BLF shows Unknown (no SUBSCRIBE in v1.1).
- Killed-app push needs Firebase + a push gateway (above).
- Windows has no native CallKit — in-app incoming screen only.
- **Smoothness is phone/PC-proven only**: CI cannot measure frames. The
  animations are spring/easeOutCubic with an isolated call timer and
  ListView.builder everywhere, but 60fps is Rafi's phone/PC test to confirm.
- No live SIP call has been tested yet — headless/CI builds only. The VM
  cannot test UDP at all (its egress blocks outbound UDP). Rafi's live test
  is the proof: Android app → amarip.net account → Diagnostics → Test
  connection → green Registered pill.

## Licences

XCALL is open source. The native engine, `flutter_phone_lib`
(vialerapp.com), is **AGPL-3.0** (Linphone SDK) — the XCALL repo is public,
so the source is available as the licence requires.

## Privacy

No passwords, tokens or API keys are in this repo. SIP passwords live in the
OS secure store. Backups and QR codes never include passwords.
