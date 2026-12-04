import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';

/// Dart API for the Windows Linphone plugin (channel `xcall_linphone`).
///
/// The native side runs one LinphoneCore on its own worker thread. Method
/// calls only enqueue commands; results arrive as JSON event maps from
/// [pollEvents], which the caller drains on a timer (every 250 ms).
/// Event shapes (all maps):
///   {"type":"registration","accountId":..,"state":"ok|failed|progress|cleared|none","reason":..}
///   {"type":"call_state","callId":int,"state":"incoming|progress|ringing|connected|held|ended|failed|released","remote":..,"displayName":..,"reason":..}
///   {"type":"call_failed","callId":int,"reason":..}
///   {"type":"message","from":..,"body":..}
///   {"type":"message_failed","target":..,"reason":..}
class XCallLinphone {
  static const MethodChannel _channel = MethodChannel('xcall_linphone');

  static bool _initialized = false;

  /// Starts the native core (idempotent). Safe to call on any platform —
  /// on non-Windows there is no native implementation and the call throws
  /// MissingPluginException, which callers must handle.
  static Future<void> ensureInitialized() async {
    if (_initialized) return;
    await _channel.invokeMethod<void>('initialize');
    _initialized = true;
  }

  static Future<void> register({
    required String accountId,
    required String username,
    required String password,
    required String domain,
    required String host,
    required int port,
    required String transport, // 'UDP' | 'TLS'
    required String displayName,
    required String stun,
  }) async {
    await _channel.invokeMethod<void>('register', {
      'accountId': accountId,
      'username': username,
      'password': password,
      'domain': domain,
      'host': host,
      'port': port,
      'transport': transport,
      'displayName': displayName,
      'stun': stun,
    });
  }

  static Future<void> unregister() async {
    await _channel.invokeMethod<void>('unregister');
  }

  /// Places a call to a full SIP URI (e.g. `sip:1001@amarip.net`).
  /// Returns the native call id (an int); call progress arrives as
  /// `call_state` events for that id.
  static Future<int> call(String target) async {
    final id = await _channel.invokeMethod<int>('call', {'target': target});
    return id ?? 0;
  }

  static Future<void> answer(int callId) async {
    await _channel.invokeMethod<void>('answer', {'callId': callId});
  }

  static Future<void> hangup(int callId) async {
    await _channel.invokeMethod<void>('hangup', {'callId': callId});
  }

  static Future<void> sendDtmf(int callId, String tone) async {
    await _channel.invokeMethod<void>(
        'sendDtmf', {'callId': callId, 'tone': tone});
  }

  static Future<void> hold(int callId, bool hold) async {
    await _channel.invokeMethod<void>('hold', {'callId': callId, 'hold': hold});
  }

  static Future<void> setMuted(bool muted) async {
    await _channel.invokeMethod<void>('setMuted', {'muted': muted});
  }

  static Future<void> setSpeaker(bool on) async {
    await _channel.invokeMethod<void>('setSpeaker', {'on': on});
  }

  /// Blind transfer (REFER) to a full SIP URI.
  static Future<void> transfer(int callId, String target) async {
    await _channel.invokeMethod<void>(
        'transfer', {'callId': callId, 'target': target});
  }

  /// Attended transfer: move the first (held) call onto the second call.
  static Future<void> completeAttendedTransfer(
      int firstCallId, int secondCallId) async {
    await _channel.invokeMethod<void>('completeAttendedTransfer',
        {'firstCallId': firstCallId, 'secondCallId': secondCallId});
  }

  /// Sends a SIP MESSAGE. Returns true when the native side accepted it
  /// for sending (delivery depends on the server).
  static Future<bool> sendMessage(String target, String body) async {
    final ok = await _channel.invokeMethod<bool>(
        'sendMessage', {'target': target, 'body': body});
    return ok ?? false;
  }

  /// Drains queued native events (JSON strings decoded to maps).
  static Future<List<Map<String, dynamic>>> pollEvents() async {
    final raw = await _channel.invokeMethod<List<dynamic>>('pollEvents');
    if (raw == null) return const [];
    final out = <Map<String, dynamic>>[];
    for (final item in raw) {
      if (item is String && item.isNotEmpty) {
        try {
          final decoded = jsonDecode(item);
          if (decoded is Map<String, dynamic>) out.add(decoded);
        } catch (_) {}
      }
    }
    return out;
  }

  static Future<String> getRegistrationState() async {
    final s = await _channel.invokeMethod<String>('getRegistrationState');
    return s ?? 'unknown';
  }
}
