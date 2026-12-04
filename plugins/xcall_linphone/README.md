# xcall_linphone

Windows-only Flutter plugin wrapping the **Linphone C API** (liblinphone
5.3.19, Desktop SDK) so XCALL can do raw SIP over UDP/TLS on Windows.
Android uses `flutter_phone_lib` instead; this plugin is never built for
Android.

## How it works

One `LinphoneCore` on a dedicated worker thread (`linphone_core_iterate`
every 20 ms). Dart method calls only enqueue commands; results arrive as
JSON events drained by `XCallLinphone.pollEvents()` on a 250 ms timer.
No Flutter API is called from the worker thread.

## Building

The Linphone SDK is **not** in the repo (72 MB). Before `flutter build
windows`, download
`linphone-sdk-Desktop-5.3.19.zip` from
https://download.linphone.org/releases/windows/sdk/ and extract its
`win32/` folder to `<xcall-repo>/windows/linphone-sdk/`, or set the
`LINPHONE_SDK_DIR` environment variable. CI does this automatically (see
`.github/workflows/build-apk.yml`). The plugin's CMakeLists links
`liblinphone.lib` and bundles the SDK runtime DLLs next to `xcall.exe`.

Linphone is dual-licensed GPLv3 / commercial (Belledonne Communications).
XCALL is a public repo; the SDK is used under GPLv3 terms (see the app
README).
