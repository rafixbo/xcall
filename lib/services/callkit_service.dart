import 'dart:io';

import 'package:flutter_callkit_incoming/entities/entities.dart';
import 'package:flutter_callkit_incoming/flutter_callkit_incoming.dart';

/// Native incoming-call UI — CallKit on iOS, full-screen incoming +
/// ConnectionService on Android. MOBILE ONLY: every method returns
/// immediately on Windows/macOS/Linux so the desktop build compiles and
/// runs; on desktop the in-app full-screen incoming screen is the only
/// incoming UI (see README).
class CallKitService {
  static bool get supported => Platform.isAndroid || Platform.isIOS;

  static bool get _isMobile => supported;

  static Future<void> requestPermissions() async {
    if (!_isMobile) return;
    try {
      if (Platform.isAndroid) {
        await FlutterCallkitIncoming.requestFullIntentPermission();
      }
    } catch (_) {}
  }

  static Future<void> showIncoming({
    required String id,
    required String name,
    required String handle,
    String appName = 'XCALL',
  }) async {
    if (!_isMobile) return;
    try {
      final params = CallKitParams(
        id: id,
        nameCaller: name,
        appName: appName,
        handle: handle,
        type: 0, // 0 = audio call
        duration: 30000,
        missedCallNotification: const NotificationParams(
          showNotification: true,
          isShowCallback: true,
          subtitle: 'Missed call',
          callbackText: 'Call back',
        ),
        android: const AndroidParams(
          isCustomNotification: true,
          isShowLogo: false,
          ringtonePath: 'system_ringtone_default',
          backgroundColor: '#0B0F14',
          actionColor: '#10B981',
          textColor: '#ffffff',
          textAccept: 'Accept',
          textDecline: 'Decline',
        ),
        ios: const IOSParams(
          iconName: 'CallKitLogo',
          handleType: 'generic',
          supportsVideo: true,
          supportsDTMF: true,
          supportsHolding: true,
          supportsGrouping: false,
          supportsUngrouping: false,
          ringtonePath: 'system_ringtone_default',
        ),
      );
      await FlutterCallkitIncoming.showCallkitIncoming(params);
    } catch (_) {}
  }

  static Future<void> showOutgoing({
    required String id,
    required String name,
    required String handle,
  }) async {
    if (!_isMobile) return;
    try {
      await FlutterCallkitIncoming.startCall(CallKitParams(
        id: id,
        nameCaller: name,
        appName: 'XCALL',
        handle: handle,
        type: 0,
        duration: 30000,
      ));
    } catch (_) {}
  }

  static Future<void> setConnected(String id) async {
    if (!_isMobile) return;
    try {
      await FlutterCallkitIncoming.setCallConnected(id);
    } catch (_) {}
  }

  static Future<void> endCall(String id) async {
    if (!_isMobile) return;
    try {
      await FlutterCallkitIncoming.endCall(id);
    } catch (_) {}
  }

  static Future<void> endAllCalls() async {
    if (!_isMobile) return;
    try {
      await FlutterCallkitIncoming.endAllCalls();
    } catch (_) {}
  }

  /// Stream of native CallKit actions (accept / decline / end / timeout…).
  /// Empty on desktop.
  static Stream<CallEvent?> get onEvent {
    if (!_isMobile) return const Stream.empty();
    return FlutterCallkitIncoming.onEvent;
  }
}
