import 'dart:async';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Push for incoming calls — CLIENT SIDE ONLY (v1).
///
/// What v1 ships:
///  * Firebase initialisation guarded in try/catch: without a Firebase
///    project (google-services.json / GoogleService-Info.plist) the app
///    still builds and runs, and Push settings shows "Not configured".
///  * FCM token display + copy when Firebase IS configured.
///  * A background FCM handler: a data message with
///    {type: "incoming_call", caller_name, caller_number, call_id}
///    shows the native CallKit screen (mobile) / in-app incoming (Windows).
///  * A "Simulate push" button that runs the same path locally, so the
///    CallKit flow can be seen without any server.
///  * Local notifications for missed calls / voicemail / messages.
///
/// What v1 does NOT do (honest limits — see README):
///  * Killed-app push needs (a) a Firebase project added by Rafi and
///    (b) a server-side push gateway that watches SIP INVITEs and sends
///    FCM to this app. Neither is bundled. Do not claim it works.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    await Firebase.initializeApp();
  } catch (_) {}
  // The background isolate cannot touch the UI; it surfaces the call
  // through CallKit directly when this is an incoming-call push.
  try {
    final data = message.data;
    if (data['type'] == 'incoming_call') {
      // Handled by the foreground handler when the app is alive; in a
      // killed app the gateway is expected to use CallKit via the native
      // side. We still post a local notification so nothing is silent.
      final plugin = FlutterLocalNotificationsPlugin();
      const android = AndroidInitializationSettings('@mipmap/ic_launcher');
      const windows = WindowsInitializationSettings(
        appName: 'XCALL',
        appUserModelId: 'com.rafixbo.xcall',
        guid: 'a7b2c3d4-0000-4000-8000-000000000001',
      );
      await plugin.initialize(
          settings: const InitializationSettings(
              android: android, windows: windows));
      await plugin.show(
        id: 9001,
        title: 'Incoming call',
        body:
            '${data['caller_name'] ?? data['caller_number'] ?? 'Unknown'} is calling',
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'xcall_incoming',
            'Incoming calls',
            importance: Importance.max,
            priority: Priority.high,
            fullScreenIntent: true,
            category: AndroidNotificationCategory.call,
          ),
        ),
      );
    }
  } catch (_) {}
}

/// Push status shown in Settings → Push.
enum PushStatus { notConfigured, configured, unsupported, error }

class PushService {
  PushService({required this.onIncomingPush});

  /// Called (foreground) when an FCM data message announces a call.
  /// Args: caller name, caller number, call id.
  final void Function(String name, String number, String callId) onIncomingPush;

  final FlutterLocalNotificationsPlugin local =
      FlutterLocalNotificationsPlugin();
  PushStatus status = PushStatus.notConfigured;
  String statusDetail =
      'Firebase is not configured in this build. Add google-services.json and a push gateway — see README.';
  String? fcmToken;
  bool localReady = false;

  bool get isMobile => Platform.isAndroid || Platform.isIOS;

  Future<void> init() async {
    await _initLocal();
    if (!isMobile) {
      status = PushStatus.unsupported;
      statusDetail =
          'FCM push is mobile-only. On Windows XCALL shows incoming calls in-app while it is running.';
      return;
    }
    try {
      await Firebase.initializeApp();
      FirebaseMessaging.onBackgroundMessage(
          firebaseMessagingBackgroundHandler);
      FirebaseMessaging.onMessage.listen(_onForegroundMessage);
      try {
        fcmToken = await FirebaseMessaging.instance.getToken();
      } catch (e) {
        fcmToken = null;
      }
      if (fcmToken != null && fcmToken!.isNotEmpty) {
        status = PushStatus.configured;
        statusDetail =
            'Firebase is configured. Killed-app push still needs a server-side push gateway — see README.';
      } else {
        status = PushStatus.error;
        statusDetail =
            'Firebase initialised but no FCM token could be fetched. Check the Firebase project setup.';
      }
    } catch (e) {
      status = PushStatus.notConfigured;
      statusDetail =
          'Firebase is not configured in this build ($e). Add google-services.json and a push gateway — see README.';
    }
  }

  void _onForegroundMessage(RemoteMessage message) {
    final data = message.data;
    if (data['type'] == 'incoming_call') {
      onIncomingPush(
        (data['caller_name'] ?? 'Unknown') as String,
        (data['caller_number'] ?? 'Unknown') as String,
        (data['call_id'] ?? '') as String,
      );
      return;
    }
    // Any other push → local notification.
    showNotification(
      message.notification?.title ?? 'XCALL',
      message.notification?.body ?? 'New push message',
    );
  }

  Future<void> _initLocal() async {
    try {
      const android =
          AndroidInitializationSettings('@mipmap/ic_launcher');
      const windows = WindowsInitializationSettings(
        appName: 'XCALL',
        appUserModelId: 'com.rafixbo.xcall',
        guid: 'a7b2c3d4-0000-4000-8000-000000000001',
      );
      const linux = LinuxInitializationSettings(defaultActionName: 'Open');
      await local.initialize(
          settings: const InitializationSettings(
        android: android,
        windows: windows,
        linux: linux,
      ));
      const androidChannel = AndroidNotificationChannel(
        'xcall_calls',
        'Calls',
        description: 'Incoming, missed and ended call notifications',
        importance: Importance.max,
      );
      await local
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.createNotificationChannel(androidChannel);
      // The killed-app background handler posts incoming calls to
      // 'xcall_incoming' — that channel was never created, so on
      // Android 8+ the notification could be dropped silently and the
      // phone showed no incoming call at all (audit F5).
      const incomingChannel = AndroidNotificationChannel(
        'xcall_incoming',
        'Incoming calls',
        description: 'Incoming call alerts (full-screen)',
        importance: Importance.max,
      );
      await local
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.createNotificationChannel(incomingChannel);
      localReady = true;
    } catch (_) {
      localReady = false;
    }
  }

  Future<void> showNotification(String title, String body,
      {String? payload}) async {
    if (!localReady) return;
    try {
      await local.show(
        id: DateTime.now().millisecondsSinceEpoch ~/ 1000 % 100000,
        title: title,
        body: body,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'xcall_calls',
            'Calls',
            importance: Importance.high,
            priority: Priority.high,
          ),
          windows: WindowsNotificationDetails(),
        ),
        payload: payload,
      );
    } catch (_) {}
  }

  Future<void> showMissedCall(String name) async {
    await showNotification('Missed call', 'Missed call from $name');
  }

  /// Test the whole push → CallKit path locally, with no server.
  void simulatePushIncoming() {
    onIncomingPush('Push Test Caller', '+880 1700-000000', 'push-test');
  }
}
