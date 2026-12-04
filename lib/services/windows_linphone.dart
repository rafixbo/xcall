import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:xcall_linphone/xcall_linphone.dart';

import '../models.dart';
import 'sip_service.dart';

/// Windows native SIP engine (UDP / TLS) via the `xcall_linphone` plugin,
/// which wraps the Linphone C API (liblinphone 5.3.19, Desktop SDK).
///
/// Same surface as the Android [LinphoneService] backend so AppState can
/// route a UDP/TLS account to it without caring which platform it runs on.
/// One native account at a time (single LinphoneCore), like Android.
/// WSS/TCP accounts stay on the sip_ua engine on every platform.
///
/// Events arrive from the native side as JSON maps drained by a 250 ms
/// poll timer; registration has the same 15 s timeout as the other
/// engines, so a stuck registration can never hang the UI again.
class WindowsLinphoneBackend {
  WindowsLinphoneBackend(this._cb);

  final SipCallbacks _cb;

  Timer? _pollTimer;
  Timer? _regTimer;
  String? _activeAccountId;
  SipAccount? _activeAccount;
  RegState _lastRegState = RegState.unknown;
  final Set<String> _startingAccounts = {};

  final Map<String, ActiveCall> _byId = {};
  ActiveCall? _outgoingProvisional;

  bool get isSupported => Platform.isWindows;

  String? get activeAccountId => _activeAccountId;

  static String _nativeId(int id) => 'win-$id';

  static int? _nativeIdOf(ActiveCall ac) {
    if (!ac.id.startsWith('win-')) return null;
    return int.tryParse(ac.id.substring(4));
  }

  Future<void> startAccount(SipAccount account, String password) async {
    if (!isSupported) {
      _cb.onRegistration(account.id, RegState.failed,
          'The Windows Linphone engine is only available on Windows.');
      return;
    }
    // One (re)registration at a time per account.
    if (!_startingAccounts.add(account.id)) return;
    try {
      await _startAccountInner(account, password);
    } finally {
      _startingAccounts.remove(account.id);
    }
  }

  Future<void> _startAccountInner(
      SipAccount account, String password) async {
    // Clean restart: stop any previous native session first (the same
    // account too — a failed core must not be re-used for a Retry),
    // unless a native call is live, in which case re-register in place.
    if (_activeAccountId != null &&
        _byId.isEmpty &&
        _outgoingProvisional == null) {
      await stopAccount(_activeAccountId!);
    }
    _activeAccountId = account.id;
    _activeAccount = account;
    _lastRegState = RegState.registering;
    _cb.onRegistration(account.id, RegState.registering,
        'Connecting to ${account.attemptedEndpoint}…');
    // Arm the 15 s timeout BEFORE any await that could hang
    // (ensureInitialized / register). Without this, a hanging native
    // call left the UI on "Registering…" forever.
    _regTimer?.cancel();
    _regTimer = Timer(const Duration(seconds: 15), () {
      if (_activeAccountId == account.id &&
          _lastRegState == RegState.registering) {
        _cb.onRegistration(account.id, RegState.failed,
            'No registration response from ${account.attemptedEndpoint} in 15s. '
            'A wrong password usually answers 401 quickly — silence usually means '
            'the wrong host/port, or UDP is blocked on this network.');
      }
    });
    try {
      await XCallLinphone.ensureInitialized();
      await XCallLinphone.register(
        accountId: account.id,
        username: account.username,
        password: password,
        domain: account.domain,
        host: account.effectiveHost,
        port: account.port,
        transport: account.transport,
        displayName: account.displayName,
        stun: account.stunServer,
      );
    } catch (e) {
      _regTimer?.cancel();
      _cb.onRegistration(account.id, RegState.failed,
          'Windows Linphone engine failed to start: $e');
      return;
    }
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(milliseconds: 250), (_) {
      unawaited(_pollEvents());
    });
  }

  Future<void> stopAccount(String accountId) async {
    _regTimer?.cancel();
    if (_activeAccountId == accountId) {
      _activeAccountId = null;
      _activeAccount = null;
      _byId.clear();
      _outgoingProvisional = null;
      _pollTimer?.cancel();
      _pollTimer = null;
      try {
        await XCallLinphone.unregister();
      } catch (_) {}
    }
  }

  Future<void> stopAll() async {
    if (_activeAccountId != null) await stopAccount(_activeAccountId!);
  }

  void dispose() {
    _pollTimer?.cancel();
    _regTimer?.cancel();
  }

  Future<void> _pollEvents() async {
    if (_activeAccountId == null) return;
    List<Map<String, dynamic>> events;
    try {
      events = await XCallLinphone.pollEvents();
    } catch (_) {
      return;
    }
    for (final e in events) {
      _handleEvent(e);
    }
  }

  void _handleEvent(Map<String, dynamic> e) {
    final accountId = _activeAccountId;
    if (accountId == null) return;
    final type = e['type'] as String? ?? '';
    switch (type) {
      case 'registration': {
        final state = e['state'] as String? ?? '';
        final reason = e['reason'] as String? ?? '';
        switch (state) {
          case 'ok':
            _lastRegState = RegState.registered;
            _regTimer?.cancel();
            _cb.onRegistration(accountId, RegState.registered,
                'Registered via Linphone (${_activeAccount?.transport ?? 'UDP'})');
            break;
          case 'failed':
            _lastRegState = RegState.failed;
            _regTimer?.cancel();
            // The native reason can be the unhelpful enum name "None"
            // when the failure came from the poller with no SIP answer.
            final useful = reason.isEmpty || reason == 'None'
                ? 'Registration failed on ${_activeAccount?.attemptedEndpoint ?? ''} — no answer from the server (wrong host/port, or UDP blocked).'
                : reason;
            _cb.onRegistration(accountId, RegState.failed, useful);
            break;
          case 'cleared':
            _lastRegState = RegState.unregistered;
            _cb.onRegistration(accountId, RegState.unregistered, '');
            break;
          default:
            // progress / none: stay on Registering…; the 15 s timer
            // is the backstop.
            break;
        }
        break;
      }
      case 'incoming':
      case 'call_state': {
        _handleCallEvent(e);
        break;
      }
      case 'call_failed': {
        final id = e['callId'];
        final reason = e['reason'] as String? ?? '';
        final provisional = _outgoingProvisional;
        if (provisional != null &&
            (id == null || _nativeIdOf(provisional) == id)) {
          provisional.state = ActiveCallState.failed;
          provisional.endReason = reason.isEmpty ? null : reason;
          _outgoingProvisional = null;
          _cb.onCallState(provisional);
        }
        break;
      }
      case 'message': {
        final from = e['from'] as String? ?? '';
        final body = e['body'] as String? ?? '';
        if (body.isNotEmpty) _cb.onMessage(accountId, from, body);
        break;
      }
      case 'message_failed': {
        // Outgoing SIP MESSAGE failed at the native layer; the send
        // was already reported as accepted, so log it via transport.
        final target = e['target'] as String? ?? '';
        final reason = e['reason'] as String? ?? '';
        _cb.onTransport(accountId,
            'SIP MESSAGE to $target failed: ${reason.isEmpty ? 'native error' : reason}');
        break;
      }
      default:
        break;
    }
  }

  void _handleCallEvent(Map<String, dynamic> e) {
    final accountId = _activeAccountId;
    if (accountId == null) return;
    final rawId = e['callId'];
    if (rawId is! int) return;
    final id = _nativeId(rawId);
    final state = e['state'] as String? ?? '';
    final remote = e['remote'] as String? ?? '';
    final displayName = e['displayName'] as String? ?? '';
    final reason = e['reason'] as String? ?? '';

    if (state == 'incoming') {
      final call = ActiveCall(
        id: id,
        remoteNumber: remote.isEmpty ? 'Unknown' : remote,
        remoteName: displayName.isEmpty ? null : displayName,
        direction: CallDirection.incoming,
        accountId: accountId,
        isNative: true,
      );
      _byId[id] = call;
      _cb.onIncomingCall(call);
      return;
    }

    final call = _byId[id] ?? _outgoingProvisional;
    if (call == null) return;
    // First progress event for an outgoing call binds the provisional
    // object to its native id.
    if (!_byId.containsKey(id)) _byId[id] = call;
    switch (state) {
      case 'progress':
      case 'ringing':
        call.state = ActiveCallState.ringing;
        break;
      case 'connected':
        call.state = ActiveCallState.connected;
        call.connectedAt ??= DateTime.now();
        break;
      case 'held':
        call.state = ActiveCallState.held;
        call.held = true;
        break;
      case 'ended':
        call.state = ActiveCallState.ended;
        call.endReason = reason.isEmpty ? null : reason;
        break;
      case 'failed':
        call.state = ActiveCallState.failed;
        call.endReason = reason.isEmpty ? null : reason;
        break;
      case 'released':
        _byId.remove(id);
        if (_outgoingProvisional?.id == id) _outgoingProvisional = null;
        return;
      default:
        return;
    }
    _cb.onCallState(call);
    if (call.state == ActiveCallState.ended ||
        call.state == ActiveCallState.failed) {
      _byId.remove(id);
      if (_outgoingProvisional?.id == id) _outgoingProvisional = null;
    }
  }

  String _normalizeTarget(String target) {
    var t = target.trim();
    if (t.startsWith('sip:')) t = t.substring(4);
    if (t.contains('@')) return 'sip:$t';
    final domain = _activeAccount?.domain ?? '';
    return 'sip:$t@$domain';
  }

  Future<ActiveCall?> makeCall(String accountId, String target,
      {bool video = false}) async {
    if (!isSupported) return null;
    final dest = _normalizeTarget(target);
    int nativeId;
    try {
      nativeId = await XCallLinphone.call(dest);
    } on MissingPluginException {
      return null;
    } catch (_) {
      return null;
    }
    if (nativeId == 0) return null;
    final provisional = ActiveCall(
      id: _nativeId(nativeId),
      remoteNumber: dest,
      direction: CallDirection.outgoing,
      accountId: accountId,
      isVideo: false, // native calls are audio-only, like Android
      isNative: true,
    );
    _byId[provisional.id] = provisional;
    _outgoingProvisional = provisional;
    return provisional;
  }

  Future<void> answerCall(ActiveCall ac) async {
    if (ac.isDemo) return;
    final id = _nativeIdOf(ac);
    if (id == null) return;
    try {
      await XCallLinphone.answer(id);
    } catch (_) {}
  }

  Future<void> hangupCall(ActiveCall ac) async {
    if (ac.isDemo) return;
    final id = _nativeIdOf(ac);
    if (id == null) return;
    try {
      await XCallLinphone.hangup(id);
    } catch (_) {}
    _byId.remove(ac.id);
    if (_outgoingProvisional?.id == ac.id) _outgoingProvisional = null;
  }

  void muteCall(ActiveCall ac, bool mute) {
    ac.muted = mute;
    if (ac.isDemo) {
      _cb.onCallState(ac);
      return;
    }
    try {
      unawaited(XCallLinphone.setMuted(mute));
    } catch (_) {}
  }

  void holdCall(ActiveCall ac, bool hold) {
    if (ac.isDemo) {
      ac.held = hold;
      ac.state = hold ? ActiveCallState.held : ActiveCallState.connected;
      _cb.onCallState(ac);
      return;
    }
    final id = _nativeIdOf(ac);
    if (id == null) return;
    ac.held = hold;
    ac.state = hold ? ActiveCallState.held : ActiveCallState.connected;
    try {
      unawaited(XCallLinphone.hold(id, hold));
    } catch (_) {}
    _cb.onCallState(ac);
  }

  void sendDtmf(ActiveCall ac, String tone) {
    if (ac.isDemo) return;
    final id = _nativeIdOf(ac);
    if (id == null) return;
    try {
      unawaited(XCallLinphone.sendDtmf(id, tone));
    } catch (_) {}
  }

  void blindTransfer(ActiveCall ac, String target) {
    if (ac.isDemo) return;
    final id = _nativeIdOf(ac);
    if (id == null) return;
    try {
      unawaited(XCallLinphone.transfer(id, _normalizeTarget(target)));
    } catch (_) {}
  }

  /// Attended transfer: the held call is the transferer, the connected
  /// call is the transfer target.
  Future<void> completeAttendedTransfer() async {
    ActiveCall? held;
    ActiveCall? connected;
    for (final c in _byId.values) {
      if (c.state == ActiveCallState.held && held == null) held = c;
      if (c.state == ActiveCallState.connected && connected == null) {
        connected = c;
      }
    }
    if (held == null || connected == null) return;
    final first = _nativeIdOf(held);
    final second = _nativeIdOf(connected);
    if (first == null || second == null) return;
    try {
      await XCallLinphone.completeAttendedTransfer(first, second);
    } catch (_) {}
  }

  void setSpeaker(ActiveCall ac, bool on) {
    ac.speaker = on;
    // Windows has no earpiece: audio already goes to the system default
    // output device. The native side records success so the toggle
    // stays in sync; see README.
    try {
      unawaited(XCallLinphone.setSpeaker(on));
    } catch (_) {}
    _cb.onCallState(ac);
  }

  Future<bool> sendSipMessage(
      String accountId, String target, String body) async {
    if (!isSupported) return false;
    try {
      return await XCallLinphone.sendMessage(_normalizeTarget(target), body);
    } catch (_) {
      return false;
    }
  }
}
