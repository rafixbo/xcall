# xcall_linphone

Windows-only Flutter plugin wrapping the **Linphone C API** (liblinphone
5.3.x) so XCALL can do raw SIP over UDP/TLS on Windows. Android uses
`flutter_phone_lib` instead; this plugin is never built for Android.

## How it works

One `LinphoneCore` on a dedicated worker thread (`linphone_core_iterate`
every 20 ms). Dart method calls only enqueue commands; results arrive as
JSON events drained by `XCallLinphone.pollEvents()` on a 250 ms timer.
No Flutter API is called from the worker thread.

## Building — the x64 problem

The Linphone SDK is **not** in the repo, and the official Desktop SDK zip
(`linphone-sdk-Desktop-5.3.19.zip`) is **32-bit only** — its `.lib`/`.dll`
are i386 and cannot link into an x64 Flutter Windows build (53x LNK2019).
There is no x64 Desktop SDK zip. So the x64 SDK is assembled from two
official sources (CI does this automatically, see
`.github/workflows/build-apk.yml`):

1. **Headers** — download `linphone-sdk-Desktop-5.3.19.zip` from
   https://download.linphone.org/releases/windows/sdk/ and extract its
   `win32/include/` folder to `<xcall-repo>/windows/linphone-sdk/include/`.
2. **x64 DLLs** — download the Linphone 5.3.4 desktop app installer
   (`Linphone-5.3.4-win64.exe`, same 5.3.x era as the headers) from
   https://download.linphone.org/releases/windows/app/, extract it
   (7z) or install it silently (`/S /D=<dir>`), and copy the DLL
   dependency closure starting from `liblinphone.dll` + `bctoolbox.dll`
   into `<xcall-repo>/windows/linphone-sdk/bin/`.
3. **Import libs** — the app ships no `.lib` files, so generate them from
   the DLL exports with MSVC `dumpbin /exports` + `lib /def:... /machine:x64`
   into `<xcall-repo>/windows/linphone-sdk/lib/liblinphone.lib` and
   `bctoolbox.lib`. Do NOT parse the dumpbin text output — two CI runs
   produced 0 matches from it. Instead use the helper in this folder,
   which reads the PE export table directly:
   `python windows/gen_import_lib.py <path-to-dll> <out.def>`, then
   `lib /def:<out.def> /out:<lib> /machine:x64`.

Or set the `LINPHONE_SDK_DIR` environment variable to an already-assembled
SDK directory with the same `include/`, `lib/`, `bin/` layout.

Linphone is dual-licensed GPLv3 / commercial (Belledonne Communications).
XCALL is a public repo; the SDK is used under GPLv3 terms (see the app
README).
