package com.rafixbo.xcall

import io.flutter.app.FlutterApplication
import org.openvoipalliance.flutterphonelib.startPhoneLib

/// Custom Application so the Linphone engine (flutter_phone_lib) can start
/// natively — including when the app was killed and an incoming UDP/TLS call
/// wakes it. The Dart side still drives everything through
/// LinphoneService; this only hands the native plugin its activity.
class XCallApplication : FlutterApplication() {
    override fun onCreate() {
        super.onCreate()
        startPhoneLib(MainActivity::class.java)
    }
}
