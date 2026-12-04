# XCALL — SIP Softphone for Android & Windows

**XCALL** is a beautiful, Groundwire/PortSIP-style SIP softphone built with Flutter.
One codebase, two targets: **Android (APK)** and **Windows (desktop)**.
Multi-account, incoming calls with native CallKit on mobile, dialpad, recents,
contacts, SIP messaging, voicemail (MWI), transfer, call waiting, DND,
auto-answer, push scaffolding, demo mode — and a dark-first emerald UI.

> **Developer:** Nohin Tafsir Rafi / @rafixb · **Version:** 1.0.0+1

## What you need (honest requirements)

XCALL speaks **SIP over WebSocket (WSS)** — the `sip_ua` stack does **not** speak
raw UDP SIP. Your PBX / provider must expose a WebSocket endpoint, e.g.
`wss://pbx.example.com:8089/ws`. Works with:

- **Asterisk** (enable `http.conf` + a `wss` PJSIP transport)
- **FreePBX** (same — Asterisk underneath)
- **FreeSWITCH, 3CX, Kamailio, OpenSIPS** with a WSS listener

Without a WSS endpoint XCALL cannot register — that is a stack limit, not a
bug. If your provider only offers UDP SIP, ask them to enable WSS.

## Quick start

1. Install the APK (Android) or unzip + run `xcall.exe` (Windows).
2. **Settings → Add SIP account** and fill in:
   - Display name (e.g. `Rafi`)
   - SIP user / extension (e.g. `1001`)
   - Password (stored in secure storage — Keystore / Keychain / Windows DPAPI)
   - Domain / host (e.g. `pbx.example.com`)
   - WebSocket URL — leave blank to auto-derive `wss://<domain>:8089/ws`
   - Transport: WSS (default) or TCP
   - STUN server, voicemail number (optional)
3. Tap **Save & register**. A green dot means registered.
4. Dial from the Dialpad tab. Incoming calls ring full-screen.

**No server yet?** Turn on **Demo mode** (Settings → Demo mode). It simulates
an incoming call in 5 seconds, plus fake contacts/recents, an incoming SMS and
a push-simulated call — so every screen can be seen with no server at all.
Demo is clearly labelled in the UI.

## Features

- **Multi-account, simultaneous registration** — add/edit/delete accounts;
  every account registers on its own WebSocket. Per-call account picker on
  the dialpad. Passwords in `flutter_secure_storage`, never in backups/QR.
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

## Feature matrix

| Feature | Android | Windows | Needs server / Firebase | Status |
|---|---|---|---|---|
| SIP register / call (WSS) | ✅ | ✅ | SIP server with WSS | Live |
| Multi-account simultaneous | ✅ | ✅ | — | Live |
| Incoming call (in-app screen) | ✅ | ✅ | — | Live |
| Incoming call (native CallKit) | ✅ | ❌ mobile-only | — | Live (mobile) |
| Video calling | ✅ | ✅ | Remote video support | Live |
| Blind + attended transfer | ✅ | ✅ | PBX REFER support | Live |
| Call waiting / swap / hold | ✅ | ✅ | — | Live |
| Conference merge | ❌ | ❌ | Server mixing / bridge | **v2** — sip_ua has no merge API |
| SIP MESSAGE chats | ✅ | ✅ | Server MESSAGE support | Live (sent/failed only) |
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
and uploads `xcall-android-apk-v1` and `xcall-windows-v1` artifacts.

## Known limits (v1, honest)

- SIP over WebSocket only — no raw UDP SIP.
- Conference merge is disabled — no merge API in `sip_ua` (needs a server
  conference bridge).
- Carrier SMS is not in v1.
- Call recording is microphone-only.
- Presence/BLF shows Unknown (no SUBSCRIBE in v1).
- Killed-app push needs Firebase + a push gateway (above).
- Windows has no native CallKit — in-app incoming screen only.
- No live call has been tested yet — headless/CI builds only. Rafi's live
  test (register + one real call on his own PBX) is still owed.

## Privacy

No passwords, tokens or API keys are in this repo. SIP passwords live in the
OS secure store. Backups and QR codes never include passwords.
