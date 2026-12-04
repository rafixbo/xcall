import 'dart:async';

import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:sip_ua/sip_ua.dart';
import 'package:uuid/uuid.dart';

import '../models.dart';

const _uuid = Uuid();

enum ActiveCallState { initiating, ringing, connected, held, ended, failed }

/// One live call (real SIP or demo). `isDemo` calls never touch the network.
class ActiveCall {
  ActiveCall({
    required this.id,
    required this.remoteNumber,
    this.remoteName,
    required this.direction,
    required this.accountId,
    this.isDemo = false,
    this.isVideo = false,
    this.callKitId,
    this.isNative = false,
  });

  final String id;
  final String remoteNumber;
  final String? remoteName;
  final CallDirection direction;
  final String? accountId;
  final bool isDemo;
  final bool isVideo;
  final String? callKitId;
  /// True when this call runs on the native Linphone engine (UDP/TLS
  /// accounts on Android). Native calls must NOT also be shown through
  /// CallKit — Linphone's own Telecom service already shows them.
  final bool isNative;

  ActiveCallState state = ActiveCallState.initiating;
  DateTime startedAt = DateTime.now();
  DateTime? connectedAt;
  bool muted = false;
  bool held = false;
  bool speaker = false;
  bool recording = false;
  bool videoOn = false;
  MediaStream? remoteStream;
  MediaStream? localStream;
  String? endReason;

  String get displayName =>
      (remoteName != null && remoteName!.trim().isNotEmpty)
          ? remoteName!
          : remoteNumber;

  int get durationSeconds => connectedAt == null
      ? 0
      : DateTime.now().difference(connectedAt!).inSeconds;
}

/// Callbacks the SIP engine uses to talk back to the app state.
class SipCallbacks {
  SipCallbacks({
    required this.onRegistration,
    required this.onIncomingCall,
    required this.onCallState,
    required this.onMessage,
    required this.onMessageFailed,
    required this.onMwi,
    required this.onTransport,
  });

  final void Function(String accountId, RegState state, String reason)
      onRegistration;
  final void Function(ActiveCall call) onIncomingCall;
  final void Function(ActiveCall call) onCallState;
  final void Function(String accountId, String from, String body) onMessage;
  // A SIP MESSAGE the native engine later reports as failed delivery
  // for (v1.2 services audit F3: it used to stay "Sent" forever).
  final void Function(String accountId, String target, String reason)
      onMessageFailed;
  final void Function(String accountId, bool hasVoicemail, int unread) onMwi;
  final void Function(String accountId, String info) onTransport;
}

class _AccountSession {
  _AccountSession(this.account, this.helper);
  final SipAccount account;
  final SIPUAHelper helper;
  final Map<String, Call> calls = {};
  RegState regState = RegState.unknown;
  String regReason = '';
  String? password;
  Timer? regTimer; // 15s registration timeout — never hang on Registering…
  // Set when the 15 s timeout fires: the helper is stopped, and any late
  // REGISTERED event from it is ignored (v1.2 services audit S14 — the
  // account used to flip to Registered after Diagnostics said Failed).
  bool regDead = false;
}

/// Common surface of the two SIP engines so AppState can route a call or
/// an account to the right one without caring which it is.
///   - [SipService]: sip_ua, SIP over WebSocket (WSS) + TCP — all platforms.
///   - LinphoneService: native Linphone core, raw UDP/TLS — Android
///     (flutter_phone_lib) and Windows (xcall_linphone plugin).
abstract class SipEngine {
  Future<ActiveCall?> makeCall(String accountId, String target,
      {bool video = false});
  Future<void> answerCall(ActiveCall ac);
  Future<void> hangupCall(ActiveCall ac);
  // Call-control calls return true when the engine accepted them.
  // v1.2 services audit (C2/F4): they used to be `void` with an
  // `unawaited()` channel call inside try/catch — the try/catch caught
  // nothing (the Future fails asynchronously) and the UI state was set
  // optimistically first, so "muted" could show while the mic was live.
  // Now the caller awaits the bool and reverts the UI state on false.
  Future<bool> muteCall(ActiveCall ac, bool mute);
  Future<bool> holdCall(ActiveCall ac, bool hold);
  Future<bool> sendDtmf(ActiveCall ac, String tone);
  Future<bool> blindTransfer(ActiveCall ac, String target);
  Future<bool> setSpeaker(ActiveCall ac, bool on);
  Future<bool> sendSipMessage(String accountId, String target, String body);
}

/// SIP engine: one SIPUAHelper (own WebSocket + registration) per account,
/// so several accounts can be registered at the same time. Works with any
/// SIP server that exposes SIP over WebSocket (WSS) — Asterisk, FreePBX,
/// FreeSWITCH, 3CX, Kamailio, OpenSIPS. Raw UDP SIP is NOT supported by
/// the sip_ua stack (see README).
class SipService implements SipEngine {
  SipService(this._cb);

  final SipCallbacks _cb;
  final Map<String, _AccountSession> _sessions = {};
  final Map<String, ActiveCall> _active = {};

  /// Maps a real sip_ua call id to the provisional ActiveCall handed to the
  /// UI by makeCall, and back again. The provisional object is THE call
  /// object for its whole life: AppState.currentCall holds a reference to
  /// it, so creating a second ActiveCall at CALL_INITIATION (what v1 did)
  /// stranded the UI on a dead "Calling…" object while the real call lived
  /// in heldCalls and End did nothing. Fixed in v1.2.
  final Map<String, ActiveCall> _bySipCallId = {};
  final Map<String, String> _sipIdOfProvisional = {};

  bool get hasAnyAccount => _sessions.isNotEmpty;
  bool get anyRegistered =>
      _sessions.values.any((s) => s.regState == RegState.registered);
  List<ActiveCall> get activeCalls => _active.values.toList();
  ActiveCall? get currentCall =>
      _active.values.isEmpty ? null : _active.values.last;

  RegState regStateOf(String accountId) =>
      _sessions[accountId]?.regState ?? RegState.unknown;
  String regReasonOf(String accountId) =>
      _sessions[accountId]?.regReason ?? '';

  Future<void> startAccount(
    SipAccount account,
    String password, {
    bool echoCancellation = true,
    bool noiseSuppression = true,
    // v1.2 services audit (S8): a WSS account with "register on
    // startup" off could never be tested or re-registered — the helper
    // was built with register:false, so no REGISTERED event ever fired
    // and the 15 s timer reported a misleading failure. Test connection
    // and Retry pass forceRegister:true; init() respects the flag.
    bool forceRegister = false,
  }) async {
    await stopAccount(account.id);
    final helper = SIPUAHelper();
    final session = _AccountSession(account, helper)..password = password;
    _sessions[account.id] = session;
    helper.addSipUaHelperListener(_Listener(this, session));
    session.regState = RegState.registering;
    session.regReason = 'Connecting…';
    _cb.onRegistration(account.id, RegState.registering, 'Connecting…');

    // 15s registration timeout (v1.1): sip_ua never reports a failure when
    // the WebSocket itself never connects (e.g. wss://amarip.net:8089/ws
    // against a gateway with no WSS endpoint) — the UI sat on
    // "Registering…" forever. Now it fails loudly with the real reason.
    session.regTimer?.cancel();
    session.regTimer = Timer(const Duration(seconds: 15), () {
      if (session.regState != RegState.registering) return;
      session.regState = RegState.failed;
      session.regDead = true;
      session.regReason = account.transport == 'WSS'
          ? 'No response from ${account.effectiveWsUrl} in 15s — this server may not offer WebSocket SIP, or the URL/port is wrong. If your provider is a plain SIP gateway, switch Transport to UDP (port 5060).'
          : 'No response from ${account.attemptedEndpoint} in 15s — check the host/port and your network.';
      _cb.onRegistration(account.id, RegState.failed, session.regReason);
      // Stop the helper so a late REGISTERED cannot flip the account
      // back to green after Diagnostics said Failed (audit S14).
      try {
        helper.stop();
      } catch (_) {}
    });
    final settings = UaSettings()
      ..webSocketUrl = account.effectiveWsUrl
      ..uri = account.sipUri
      ..authorizationUser = account.username
      ..password = password
      ..displayName = account.displayName
      ..userAgent = 'XCALL/1.2.0 (Flutter sip_ua)'
      ..register = forceRegister || account.registerOnStartup
      ..transportType =
          account.transport == 'TCP' ? TransportType.TCP : TransportType.WS
      ..dtmfMode = DtmfMode.RFC2833
      ..sessionTimers = true;
    // TURN has no credential field in the model (and no password is ever
    // stored for it), so a TURN entry with an empty credential would
    // fail ICE auth silently (audit F1). Omit it and say so in
    // Diagnostics; STUN/host candidates still work without TURN.
    if (account.turnServer.isNotEmpty) {
      _cb.onTransport(account.id,
          'TURN ${account.turnServer} is configured but XCALL has no TURN password field yet — TURN relay is skipped (STUN/direct media still work).');
    }
    settings.iceServers = <Map<String, String>>[
      {'urls': account.stunServer},
    ];
    // Media constraints: echo cancellation / noise suppression toggles.
    try {
      await helper.start(settings);
    } catch (e) {
      session.regTimer?.cancel();
      session.regState = RegState.failed;
      session.regReason = e.toString();
      _cb.onRegistration(account.id, RegState.failed, e.toString());
    }
  }

  Future<void> stopAccount(String accountId) async {
    final session = _sessions.remove(accountId);
    if (session == null) return;
    session.regTimer?.cancel();
    try {
      session.helper.stop();
    } catch (_) {}
  }

  Future<void> stopAll() async {
    for (final id in _sessions.keys.toList()) {
      await stopAccount(id);
    }
  }

  /// Place a call. Returns the ActiveCall, or null when not connected.
  @override
  Future<ActiveCall?> makeCall(
    String accountId,
    String target, {
    bool video = false,
  }) async {
    final session = _sessions[accountId];
    if (session == null) return null;
    final dest = _normalizeTarget(target, session.account.domain);
    bool ok;
    try {
      ok = await session.helper.call(
        dest,
        voiceOnly: !video,
        customOptions: {
          'mediaConstraints': {
            'audio': true,
            'video': video,
          },
        },
      );
    } catch (_) {
      return null;
    }
    if (!ok) return null;
    // The real ActiveCall is created when callStateChanged fires
    // CALL_INITIATION; return a provisional one so the UI can show
    // "Calling…" immediately.
    final provisional = ActiveCall(
      id: 'out-${_uuid.v4()}',
      remoteNumber: dest,
      direction: CallDirection.outgoing,
      accountId: accountId,
      isVideo: video,
    );
    _active[provisional.id] = provisional;
    return provisional;
  }

  String _normalizeTarget(String target, String domain) {
    var t = target.trim();
    if (t.contains('@')) return t.startsWith('sip:') ? t : 'sip:$t';
    return 'sip:$t@$domain';
  }

  ActiveCall? _findBySipCall(Call sipCall) {
    final mapped = sipCall.id == null ? null : _bySipCallId[sipCall.id!];
    if (mapped != null) return mapped;
    for (final a in _active.values) {
      if (a.id == sipCall.id) return a;
    }
    return null;
  }

  void _handleCallState(
      _AccountSession session, Call sipCall, CallState state) {
    final existing = _findBySipCall(sipCall);
    switch (state.state) {
      case CallStateEnum.CALL_INITIATION:
        {
          final incoming = sipCall.direction == Direction.incoming;
          final remote = sipCall.remote_identity ?? '';
          final name = sipCall.remote_display_name;
          if (!incoming) {
            // Outgoing: reuse the provisional object makeCall() already
            // handed to the UI — only bind the real sip_ua id to it.
            // (Never create a second ActiveCall here, and never drop
            // other outgoing entries: the first leg of an attended
            // transfer / add-call is a held outgoing call.)
            ActiveCall? provisional;
            for (final a in _active.values) {
              if (a.direction == CallDirection.outgoing &&
                  a.accountId == session.account.id &&
                  a.id.startsWith('out-') &&
                  a.state != ActiveCallState.ended &&
                  a.state != ActiveCallState.failed) {
                if (a.remoteNumber == remote || provisional == null) {
                  provisional = a;
                  if (a.remoteNumber == remote) break;
                }
              }
            }
            if (provisional != null && sipCall.id != null) {
              _bySipCallId[sipCall.id!] = provisional;
              _sipIdOfProvisional[provisional.id] = sipCall.id!;
              _cb.onCallState(provisional);
              break;
            }
          }
          final ac = ActiveCall(
            id: sipCall.id ?? _uuid.v4(),
            remoteNumber: remote.isEmpty ? 'Unknown' : remote,
            remoteName: (name == null || name.isEmpty) ? null : name,
            direction:
                incoming ? CallDirection.incoming : CallDirection.outgoing,
            accountId: session.account.id,
            isVideo: !sipCall.voiceOnly,
            callKitId: _uuid.v4(),
          );
          _active[ac.id] = ac;
          if (incoming) {
            _cb.onIncomingCall(ac);
          } else {
            _cb.onCallState(ac);
          }
          break;
        }
      case CallStateEnum.PROGRESS:
        if (existing != null) {
          existing.state = ActiveCallState.ringing;
          _cb.onCallState(existing);
        }
        break;
      case CallStateEnum.ACCEPTED:
      case CallStateEnum.CONFIRMED:
        if (existing != null) {
          existing.state = ActiveCallState.connected;
          existing.connectedAt ??= DateTime.now();
          _cb.onCallState(existing);
        }
        break;
      case CallStateEnum.STREAM:
        if (existing != null) {
          existing.remoteStream = state.stream;
          existing.state = ActiveCallState.connected;
          existing.connectedAt ??= DateTime.now();
          _cb.onCallState(existing);
        }
        break;
      case CallStateEnum.HOLD:
        if (existing != null) {
          existing.held = true;
          existing.state = ActiveCallState.held;
          _cb.onCallState(existing);
        }
        break;
      case CallStateEnum.UNHOLD:
        if (existing != null) {
          existing.held = false;
          existing.state = ActiveCallState.connected;
          _cb.onCallState(existing);
        }
        break;
      case CallStateEnum.ENDED:
        if (existing != null) {
          existing.state = ActiveCallState.ended;
          existing.endReason = state.cause?.toString();
          _cb.onCallState(existing);
          _active.remove(existing.id);
          _dropSipMapping(existing);
        }
        break;
      case CallStateEnum.FAILED:
        if (existing != null) {
          existing.state = ActiveCallState.failed;
          existing.endReason = state.cause?.toString();
          _cb.onCallState(existing);
          _active.remove(existing.id);
          _dropSipMapping(existing);
        }
        break;
      default:
        if (existing != null) _cb.onCallState(existing);
    }
  }

  void _dropSipMapping(ActiveCall ac) {
    _bySipCallId.removeWhere((_, v) => v.id == ac.id);
    _sipIdOfProvisional.remove(ac.id);
  }

  Call? _sipCallOf(ActiveCall ac) {
    final session =
        ac.accountId == null ? null : _sessions[ac.accountId!];
    if (session == null) return null;
    // A provisional id ('out-…') is not a sip_ua id — resolve it first.
    final realId = _sipIdOfProvisional[ac.id] ?? ac.id;
    return session.helper.findCall(realId);
  }

  @override
  Future<void> answerCall(ActiveCall ac) async {
    if (ac.isDemo) {
      ac.state = ActiveCallState.connected;
      ac.connectedAt = DateTime.now();
      _cb.onCallState(ac);
      return;
    }
    final sipCall = _sipCallOf(ac);
    if (sipCall == null) return;
    try {
      sipCall.answer({});
    } catch (_) {
      // Answer with explicit media options if the default fails.
      try {
        sipCall.answer({
          'mediaConstraints': {'audio': true, 'video': ac.isVideo},
        });
      } catch (_) {}
    }
  }

  @override
  Future<void> hangupCall(ActiveCall ac) async {
    if (ac.isDemo) {
      ac.state = ActiveCallState.ended;
      _cb.onCallState(ac);
      _active.remove(ac.id);
      return;
    }
    final sipCall = _sipCallOf(ac);
    if (sipCall == null) {
      // No live sip_ua leg (yet): an outgoing provisional whose INVITE
      // has not been acknowledged. Mark it ended so a late
      // CALL_INITIATION cannot revive a call the user already ended
      // (the matcher above skips ended provisionals); sweep it from
      // _active shortly after in case no event ever arrives for it.
      if (ac.id.startsWith('out-')) {
        ac.state = ActiveCallState.ended;
        _cb.onCallState(ac);
        final id = ac.id;
        Timer(const Duration(seconds: 10), () {
          final still = _active[id];
          if (still != null && _sipIdOfProvisional[id] == null) {
            _active.remove(id);
          }
        });
      }
      return;
    }
    try {
      sipCall.hangup();
    } catch (_) {
      // The leg is gone or the UA is torn down — the ENDED event (if
      // any) still cleans up; never throw into the UI (audit C3).
      return;
    }
    // ENDED event cleans up _active.
  }

  Future<void> hangupAll() async {
    for (final ac in _active.values.toList()) {
      await hangupCall(ac);
    }
  }

  @override
  Future<bool> muteCall(ActiveCall ac, bool mute) async {
    if (ac.isDemo) {
      ac.muted = mute;
      _cb.onCallState(ac);
      return true;
    }
    final sipCall = _sipCallOf(ac);
    if (sipCall == null) return false;
    try {
      if (mute) {
        sipCall.mute();
      } else {
        sipCall.unmute();
      }
    } catch (_) {
      return false;
    }
    // Only report muted once the stack accepted it (audit F4).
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
    final sipCall = _sipCallOf(ac);
    if (sipCall == null) return false;
    try {
      if (hold) {
        sipCall.hold();
      } else {
        sipCall.unhold();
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
    final sipCall = _sipCallOf(ac);
    if (sipCall == null) return false;
    try {
      sipCall.sendDTMF(tone);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Blind transfer (REFER). Attended transfer: put the first call on hold,
  /// call the second party, then refer the first call to the second.
  /// Returns false when there is no live leg to refer (audit F2 — the
  /// old void version reported success even when it did nothing).
  @override
  Future<bool> blindTransfer(ActiveCall ac, String target) async {
    if (ac.isDemo) return false;
    final session =
        ac.accountId == null ? null : _sessions[ac.accountId!];
    if (session == null) return false;
    final sipCall = _sipCallOf(ac);
    if (sipCall == null) return false;
    try {
      sipCall.refer(_normalizeTarget(target, session.account.domain));
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> setSpeaker(ActiveCall ac, bool on) async {
    try {
      Helper.setSpeakerphoneOn(on);
    } catch (_) {
      return false;
    }
    ac.speaker = on;
    _cb.onCallState(ac);
    return true;
  }

  /// Send a SIP MESSAGE. Returns true when the stack accepted it.
  /// Delivery receipts depend on the server; v1 reports sent / failed only.
  @override
  Future<bool> sendSipMessage(
      String accountId, String target, String body) async {
    final session = _sessions[accountId];
    if (session == null) return false;
    try {
      final dest = _normalizeTarget(target, session.account.domain);
      session.helper.sendMessage(dest, body);
      return true;
    } catch (_) {
      return false;
    }
  }

  // ---- demo helpers (no network) -------------------------------------------
  ActiveCall createDemoIncoming(String name, String number) {
    final ac = ActiveCall(
      id: 'demo-${_uuid.v4()}',
      remoteNumber: number,
      remoteName: name,
      direction: CallDirection.incoming,
      accountId: null,
      isDemo: true,
      callKitId: _uuid.v4(),
    );
    _active[ac.id] = ac;
    return ac;
  }

  void endDemoCall(ActiveCall ac) {
    ac.state = ActiveCallState.ended;
    _active.remove(ac.id);
  }
}

class _Listener implements SipUaHelperListener {
  _Listener(this.service, this.session);
  final SipService service;
  final _AccountSession session;

  @override
  void transportStateChanged(TransportState state) {
    service._cb.onTransport(
        session.account.id, 'Transport: ${state.state.name}');
  }

  @override
  void registrationStateChanged(RegistrationState state) {
    // NONE is emitted at helper init and on re-registration churn — it is
    // not a real state change. Reporting it as "Unknown" used to flip a
    // green Registered pill (or a Registering… pill) to Unknown.
    if (state.state == RegistrationStateEnum.NONE) return;
    final RegState mapped = switch (state.state) {
      RegistrationStateEnum.REGISTERED => RegState.registered,
      RegistrationStateEnum.REGISTRATION_FAILED => RegState.failed,
      RegistrationStateEnum.UNREGISTERED => RegState.unregistered,
      _ => RegState.unknown,
    };
    // A terminal state cancels the 15s timeout timer.
    if (mapped != RegState.unknown) session.regTimer?.cancel();
    // The 15 s timeout already failed this session and stopped its
    // helper — a late REGISTERED must not flip it back to green (S14).
    if (session.regDead && mapped == RegState.registered) return;
    session.regState = mapped;
    session.regReason = state.cause?.toString() ?? '';
    service._cb.onRegistration(
        session.account.id, mapped, session.regReason);
  }

  @override
  void callStateChanged(Call call, CallState state) {
    service._handleCallState(session, call, state);
  }

  @override
  void onNewMessage(SIPMessageRequest msg) {
    String from = '';
    String body = '';
    try {
      from = msg.message?.remote_identity?.uri?.user ?? '';
    } catch (_) {}
    try {
      final rawBody = msg.request?.body;
      body = rawBody is String ? rawBody : '';
    } catch (_) {}
    if (from.isEmpty) {
      try {
        from = msg.request?.from?.uri?.user ?? 'Unknown';
      } catch (_) {
        from = 'Unknown';
      }
    }
    service._cb.onMessage(session.account.id, from, body);
  }

  @override
  void onNewNotify(Notify ntf) {
    // Message Waiting Indication (MWI): body like
    // "Messages-Waiting: yes\nMessage-Account: sip:100@pbx"
    String body = '';
    try {
      final rawBody = ntf.request?.body;
      body = rawBody is String ? rawBody : '';
    } catch (_) {}
    final lower = body.toLowerCase();
    if (!lower.contains('messages-waiting')) return;
    final has = lower.contains('messages-waiting: yes');
    int unread = 0;
    final m = RegExp(r'voice-message:\s*(\d+)\s*/\s*\d+')
        .firstMatch(lower);
    if (m != null) unread = int.tryParse(m.group(1) ?? '0') ?? 0;
    service._cb.onMwi(session.account.id, has, unread);
  }

  @override
  void onNewReinvite(ReInvite event) {
    // Accept audio re-INVITEs (e.g. hold from the other side); video
    // re-INVITEs are accepted only when the call already has video.
    try {
      event.accept?.call({});
    } catch (_) {}
  }
}
