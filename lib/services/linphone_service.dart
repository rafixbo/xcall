import 'dart:async';
import 'dart:io';

import 'package:flutter_phone_lib/flutter_phone_lib.dart' as fpl;
import 'package:uuid/uuid.dart';

import '../models.dart';
import 'sip_service.dart';
import 'windows_linphone.dart';

const _uuid = Uuid();

/// Native SIP engine (UDP / TLS) via Linphone — Android via
/// `flutter_phone_lib` (Linphone SDK 5.5.x), Windows via the
/// `xcall_linphone` plugin wrapping the Linphone C API (Desktop SDK
/// 5.3.19, see plugins/xcall_linphone). One native account can be live
/// at a time on each platform (single LinphoneCore). WSS accounts on the
/// sip_ua engine are unaffected and stay multi-account as in v1.
///
/// v1.2: Windows is no longer "Android-only" — a UDP/TLS account on
/// Windows now registers through the real native engine instead of
/// failing fast with an explanatory message.
class LinphoneService implements SipEngine {
  LinphoneService(this._cb) : _win = WindowsLinphoneBackend(_cb);

  final SipCallbacks _cb;

  /// Windows backend. Only used when Platform.isWindows; on Android the
  /// flutter_phone_lib code below is used instead.
  final WindowsLinphoneBackend _win;

  fpl.PhoneLib? _lib;
  StreamSubscription<fpl.Event>? _eventsSub;
  String? _activeAccountId;
  Timer? _regPollTimer;
  Timer? _regWatchdog;
  // Set by the 15 s watchdog: a late `isRegistered == true` must not
  // flip the account to Registered after Diagnostics said Failed.
  bool _regTimedOut = false;
  // The core was stopped (unregistered) but the PhoneLib Dart singleton
  // must be kept: its constructor throws on a second instance, so a
  // later start re-uses it via start() instead of re-initialising.
  bool _libStopped = false;
  final Set<String> _startingAccounts = {};

  final Map<String, ActiveCall> _byFplUuid = {};
  ActiveCall? _outgoingProvisional;

  bool get isSupported => Platform.isAndroid || Platform.isWindows;

  /// The one native account currently live, if any. On Windows the
  /// live account lives in the plugin backend, not in this class.
  String? get activeAccountId =>
      Platform.isWindows ? _win.activeAccountId : _activeAccountId;

  void dispose() {
    _eventsSub?.cancel();
    _regPollTimer?.cancel();
    _regWatchdog?.cancel();
    _win.dispose();
  }

  Future<void> startAccount(SipAccount account, String password) async {
    // Windows has its own native backend (xcall_linphone plugin).
    if (Platform.isWindows) {
      await _win.startAccount(account, password);
      return;
    }
    // One (re)registration at a time per account — a second Retry tap
    // while the first is still in flight must not start a parallel core.
    if (!_startingAccounts.add(account.id)) return;
    try {
      await _startAccountAndroid(account, password);
    } finally {
      _startingAccounts.remove(account.id);
    }
  }

  Future<void> _startAccountAndroid(
      SipAccount account, String password) async {
    // Clean restart: stop any previous native session first (the same
    // account too — a failed core must not be re-used for a Retry),
    // unless a native call is live, in which case re-register in place.
    if (_activeAccountId != null &&
        _byFplUuid.isEmpty &&
        _outgoingProvisional == null) {
      await stopAccount(_activeAccountId!);
    }
    _activeAccountId = account.id;
    _regPollTimer?.cancel();
    _cb.onRegistration(
      account.id,
      RegState.registering,
      'Connecting to ${account.attemptedEndpoint}…',
    );
    // Arm the 15 s watchdog BEFORE any await that could hang
    // (initializePhoneLib / start). The 1 s poll below only starts after
    // start() returns, so without this a hanging start() left the UI on
    // "Registering…" forever — the Android "reg button does nothing" bug.
    _regWatchdog?.cancel();
    _regTimedOut = false;
    _regWatchdog = Timer(const Duration(seconds: 15), () {
      if (_activeAccountId == account.id) {
        // The timeout must actually end the attempt: stop the poll so
        // a late `isRegistered == true` cannot flip the account to
        // Registered after Diagnostics said Failed (audit S4 shape).
        _regTimedOut = true;
        _regPollTimer?.cancel();
        _cb.onRegistration(
          account.id,
          RegState.failed,
          'No registration response from ${account.attemptedEndpoint} in 15s. '
          'A wrong password usually answers 401 quickly — silence usually means '
          'the wrong host/port, or UDP is blocked on this network.',
        );
      }
    });
    try {
      final auth = fpl.Auth(
        username: account.username,
        password: password,
        domain: account.effectiveHost,
        port: account.port,
        secure: account.transport == 'TLS',
      );
      if (_lib == null) {
        final lib = await fpl.initializePhoneLib((builder) {
          builder
            ..preferences = fpl.Preferences.standard
            ..auth = auth;
          return const fpl.ApplicationSetup(
            userAgent: 'XCALL/1.2.0 (Linphone)',
          );
        });
        _lib = lib;
        _eventsSub = lib.events.listen(
          _onEvent,
          onError: (_) {},
        );
        _libStopped = false;
      } else if (_libStopped) {
        // The core was stopped by stopAccount (audit F13): the Dart
        // PhoneLib singleton cannot be re-created (its constructor
        // throws on a second instance), so re-subscribe to its event
        // stream and re-start the existing core instead.
        _eventsSub = _lib!.events.listen(
          _onEvent,
          onError: (_) {},
        );
        _libStopped = false;
      }
      await _lib!.start(fpl.Preferences.standard, auth);
      // flutter_phone_lib has no registration event — poll isRegistered.
      // 15s timeout, same as the sip_ua engine: never hang on Registering…
      var waited = 0;
      var polling = false;
      _regPollTimer = Timer.periodic(const Duration(seconds: 1), (t) async {
        // A slow isRegistered must not let ticks overlap (audit F15).
        if (polling) return;
        polling = true;
        try {
          waited++;
          bool registered = false;
          try {
            registered = await _lib?.isRegistered ?? false;
          } catch (_) {}
          // The account was stopped/replaced mid-poll, or the 15 s
          // watchdog already failed it — never report on a dead session.
          if (_activeAccountId != account.id || _regTimedOut) {
            t.cancel();
            return;
          }
          if (registered) {
            t.cancel();
            _regWatchdog?.cancel();
            _cb.onRegistration(
              account.id,
              RegState.registered,
              'Registered via Linphone (${account.transport})',
            );
            return;
          }
          if (waited >= 15) {
            t.cancel();
            _regWatchdog?.cancel();
            _regTimedOut = true;
            _cb.onRegistration(
              account.id,
              RegState.failed,
              'No registration response from ${account.attemptedEndpoint} in 15s. '
              'A wrong password usually answers 401 quickly — silence usually means '
              'the wrong host/port, or UDP is blocked on this network.',
            );
          }
        } finally {
          polling = false;
        }
      });
    } catch (e) {
      _regPollTimer?.cancel();
      _regWatchdog?.cancel();
      _cb.onRegistration(account.id, RegState.failed, e.toString());
    }
  }

  Future<void> stopAccount(String accountId) async {
    if (Platform.isWindows) {
      await _win.stopAccount(accountId);
      return;
    }
    // Only cancel the timers when THIS account is the live one (audit
    // S5): stopping account A used to cancel account B's backstop.
    if (_activeAccountId == accountId) {
      _regPollTimer?.cancel();
      _regWatchdog?.cancel();
      _activeAccountId = null;
      _byFplUuid.clear();
      _outgoingProvisional = null;
      // Really stop the core (audit F13): cancel the event subscription
      // so a stale event cannot create an incoming call after
      // unregister. _lib itself is KEPT — PhoneLib's constructor throws
      // on a second instance, so a later start re-uses it; _libStopped
      // is what tells makeCall the core is down.
      _eventsSub?.cancel();
      _eventsSub = null;
      try {
        await _lib?.stop();
      } catch (_) {}
      _libStopped = true;
    }
  }

  Future<void> stopAll() async {
    if (Platform.isWindows) {
      await _win.stopAll();
      return;
    }
    if (_activeAccountId != null) await stopAccount(_activeAccountId!);
  }

  /// Place a call. Returns a provisional ActiveCall immediately (the real
  /// call object is the same instance — the OutgoingCallStarted event
  /// updates it in place so AppState's currentCall never swaps identity).
  @override
  Future<ActiveCall?> makeCall(
    String accountId,
    String target, {
    bool video = false,
  }) async {
    if (Platform.isWindows) {
      return _win.makeCall(accountId, target, video: video);
    }
    if (!isSupported || _lib == null || _libStopped) return null;
    final dest = _normalizeTarget(target);
    try {
      await _lib!.call(dest);
    } catch (_) {
      return null;
    }
    final provisional = ActiveCall(
      id: 'lin-out-${_uuid.v4()}',
      remoteNumber: dest,
      direction: CallDirection.outgoing,
      accountId: accountId,
      isVideo: false, // video calls are not exposed by flutter_phone_lib
      isNative: true,
    );
    _outgoingProvisional = provisional;
    return provisional;
  }

  String _normalizeTarget(String target) {
    var t = target.trim();
    if (t.startsWith('sip:')) t = t.substring(4);
    return t;
  }

  @override
  Future<void> answerCall(ActiveCall ac) async {
    if (ac.isDemo) return;
    if (Platform.isWindows) {
      await _win.answerCall(ac);
      return;
    }
    try {
      await _lib?.actions.answer();
    } catch (_) {}
  }

  @override
  Future<void> hangupCall(ActiveCall ac) async {
    if (ac.isDemo) return;
    if (Platform.isWindows) {
      await _win.hangupCall(ac);
      return;
    }
    try {
      // Decline for a ringing incoming call, end otherwise.
      if (ac.direction == CallDirection.incoming &&
          ac.connectedAt == null) {
        await _lib?.actions.decline();
      } else {
        await _lib?.actions.end();
      }
    } catch (_) {}
    _byFplUuid.removeWhere((_, v) => v.id == ac.id);
    if (_outgoingProvisional?.id == ac.id) _outgoingProvisional = null;
  }

  @override
  Future<bool> muteCall(ActiveCall ac, bool mute) async {
    if (ac.isDemo) {
      ac.muted = mute;
      _cb.onCallState(ac);
      return true;
    }
    if (Platform.isWindows) {
      return _win.muteCall(ac, mute);
    }
    try {
      if (mute) {
        await _lib?.audio.mute();
      } else {
        await _lib?.audio.unmute();
      }
    } catch (_) {
      return false;
    }
    // Only report muted once the engine accepted it (audit F4).
    ac.muted = mute;
    return true;
  }

  @override
  Future<bool> holdCall(ActiveCall ac, bool hold) async {
    if (ac.isDemo) {
      ac.held = hold;
      ac.state = hold ? ActiveCallState.held : ActiveCallState.connected;
      _cb.onCallState(ac);
      return true;
    }
    if (Platform.isWindows) {
      return _win.holdCall(ac, hold);
    }
    try {
      if (hold) {
        await _lib?.actions.hold();
      } else {
        await _lib?.actions.unhold();
      }
    } catch (_) {
      return false;
    }
    ac.held = hold;
    ac.state = hold ? ActiveCallState.held : ActiveCallState.connected;
    _cb.onCallState(ac);
    return true;
  }

  @override
  Future<bool> sendDtmf(ActiveCall ac, String tone) async {
    if (ac.isDemo) return false;
    if (Platform.isWindows) {
      return _win.sendDtmf(ac, tone);
    }
    try {
      await _lib?.actions.sendDtmf(tone);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Blind transfer (REFER). On Android flutter_phone_lib exposes
  /// attended transfer only, so blindTransfer begins one and AppState
  /// completes it with [completeAttendedTransfer] once the second leg
  /// connects. On Windows the native plugin does a real blind REFER.
  @override
  Future<bool> blindTransfer(ActiveCall ac, String target) async {
    if (ac.isDemo) return false;
    if (Platform.isWindows) {
      return _win.blindTransfer(ac, target);
    }
    try {
      await _lib?.actions.beginAttendedTransfer(_normalizeTarget(target));
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> completeAttendedTransfer(
      ActiveCall held, ActiveCall connected) async {
    if (Platform.isWindows) {
      return _win.completeAttendedTransfer(held, connected);
    }
    // flutter_phone_lib's completeAttendedTransfer acts on the core's
    // current calls (no per-call args); AppState already validated the
    // two legs share an account before calling.
    try {
      await _lib?.actions.completeAttendedTransfer();
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> setSpeaker(ActiveCall ac, bool on) async {
    if (Platform.isWindows) {
      // Windows has no earpiece: audio already goes to the system
      // default output device (see WindowsLinphoneBackend.setSpeaker).
      return _win.setSpeaker(ac, on);
    }
    try {
      await _lib?.audio.routeAudio(
        on ? fpl.AudioRoute.speaker : fpl.AudioRoute.phone,
      );
    } catch (_) {
      return false;
    }
    ac.speaker = on;
    _cb.onCallState(ac);
    return true;
  }

  /// SIP MESSAGE: available on the Windows native engine (the plugin
  /// sends it via a Linphone chat room). NOT exposed by flutter_phone_lib
  /// on Android — always false there so AppState can report it honestly
  /// instead of pretending it sent.
  @override
  Future<bool> sendSipMessage(
      String accountId, String target, String body) async {
    if (Platform.isWindows) {
      return _win.sendSipMessage(accountId, target, body);
    }
    return false;
  }

  // ---- event mapping ---------------------------------------------------------
  ActiveCall? _callForState(fpl.CallSessionState? state) {
    final c = state?.activeCall ?? state?.inactiveCall;
    if (c == null) return null;
    final known = _byFplUuid[c.uuid];
    if (known != null) return known;
    return null;
  }

  void _onEvent(fpl.Event event) {
    if (event is fpl.IncomingCallReceived) {
      final c = event.state?.activeCall;
      if (c == null) return;
      final call = ActiveCall(
        id: 'lin-${c.uuid}',
        remoteNumber: c.remoteNumber,
        remoteName: c.displayName.isEmpty ? null : c.displayName,
        direction: CallDirection.incoming,
        accountId: _activeAccountId,
        isNative: true,
      );
      _byFplUuid[c.uuid] = call;
      _cb.onIncomingCall(call);
      return;
    }
    if (event is fpl.OutgoingCallStarted) {
      final c = event.state?.activeCall;
      final provisional = _outgoingProvisional;
      if (provisional != null) {
        provisional.state = ActiveCallState.ringing;
        if (c != null) _byFplUuid[c.uuid] = provisional;
        _outgoingProvisional = null;
        _cb.onCallState(provisional);
      } else if (c != null) {
        final call = ActiveCall(
          id: 'lin-${c.uuid}',
          remoteNumber: c.remoteNumber,
          remoteName: c.displayName.isEmpty ? null : c.displayName,
          direction: CallDirection.outgoing,
          accountId: _activeAccountId,
          isNative: true,
        );
        _byFplUuid[c.uuid] = call;
        _cb.onCallState(call);
      }
      return;
    }
    if (event is fpl.CallConnected) {
      final call = _callForState(event.state);
      if (call == null) return;
      call.state = ActiveCallState.connected;
      call.connectedAt ??= DateTime.now();
      _cb.onCallState(call);
      return;
    }
    if (event is fpl.CallStateUpdated) {
      final c = event.state?.activeCall ?? event.state?.inactiveCall;
      if (c == null) return;
      final call = _byFplUuid[c.uuid];
      if (call == null) return;
      if (c.state == fpl.CallState.connected) {
        call.state = ActiveCallState.connected;
        call.connectedAt ??= DateTime.now();
      } else if (c.state == fpl.CallState.ringing) {
        call.state = ActiveCallState.ringing;
      } else if (c.state == fpl.CallState.heldByLocal ||
          c.state == fpl.CallState.heldByRemote) {
        call.state = ActiveCallState.held;
        call.held = true;
      } else if (c.state == fpl.CallState.ended) {
        call.state = ActiveCallState.ended;
        call.endReason = c.reason.isEmpty ? null : c.reason;
      } else if (c.state == fpl.CallState.error) {
        call.state = ActiveCallState.failed;
        call.endReason = c.reason.isEmpty ? null : c.reason;
      }
      _cb.onCallState(call);
      if (call.state == ActiveCallState.ended ||
          call.state == ActiveCallState.failed) {
        _byFplUuid.remove(c.uuid);
      }
      return;
    }
    if (event is fpl.CallEnded) {
      // The state can be empty once the call is gone from the native
      // state (audit S7) — then the end was never delivered and the
      // call sat on screen forever. Fall back to the single live call,
      // or the outgoing provisional.
      final call = _callForState(event.state) ??
          (_byFplUuid.length == 1
              ? _byFplUuid.values.first
              : _outgoingProvisional);
      if (call == null) return;
      call.state = ActiveCallState.ended;
      _cb.onCallState(call);
      _byFplUuid.removeWhere((_, v) => v.id == call.id);
      if (_outgoingProvisional?.id == call.id) _outgoingProvisional = null;
      return;
    }
    if (event is fpl.OutgoingCallSetupFailed) {
      // The event carries only a reason — no call id (audit S7). Fail
      // the provisional if it is still waiting; otherwise the single
      // live outgoing call (OutgoingCallStarted already bound it).
      final provisional = _outgoingProvisional ??
          (_byFplUuid.values.where(
              (c) => c.direction == CallDirection.outgoing).length ==
                  1
              ? _byFplUuid.values.firstWhere(
                  (c) => c.direction == CallDirection.outgoing)
              : null);
      if (provisional != null) {
        provisional.state = ActiveCallState.failed;
        provisional.endReason = event.reason.toString();
        _outgoingProvisional = null;
        _byFplUuid.removeWhere((_, v) => v.id == provisional.id);
        _cb.onCallState(provisional);
      }
      return;
    }
    if (event is fpl.IncomingCallSetupFailed) {
      // No active incoming object to fail — the native side already
      // declined it; nothing to surface.
      return;
    }
    // CallDurationUpdated / AudioStateUpdated / transfer events: the call
    // timer is local and transfer state arrives via CallStateUpdated.
  }
}
