import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_contacts/flutter_contacts.dart' as phone;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../models.dart';
import 'callkit_service.dart';
import 'linphone_service.dart';
import 'push_service.dart';
import 'sip_service.dart';

const _secure = FlutterSecureStorage();
const _uuid = Uuid();

/// Central state for XCALL. Owns accounts, settings, recents, messages,
/// contacts, the SIP engine, CallKit, push and demo mode.
class AppState extends ChangeNotifier {
  AppState() {
    _sip = SipService(SipCallbacks(
      onRegistration: _onRegistration,
      onIncomingCall: _onIncomingCall,
      onCallState: _onCallState,
      onMessage: _onSipMessage,
      onMessageFailed: _onMessageFailed,
      onMwi: _onMwi,
      onTransport: _onTransport,
    ));
    _lin = LinphoneService(SipCallbacks(
      onRegistration: _onRegistration,
      onIncomingCall: _onIncomingCall,
      onCallState: _onCallState,
      onMessage: _onSipMessage,
      onMessageFailed: _onMessageFailed,
      onMwi: _onMwi,
      onTransport: _onTransport,
    ));
    _push = PushService(onIncomingPush: _onIncomingPush);
  }

  late final SipService _sip;
  late final LinphoneService _lin;
  late final PushService _push;
  PushService get push => _push;
  SipService get sip => _sip;

  /// The engine a call/account runs on. WSS/TCP → sip_ua (all platforms);
  /// UDP/TLS → native Linphone (Android via flutter_phone_lib, Windows
  /// via the xcall_linphone plugin).
  SipEngine _engineFor(ActiveCall c) => c.isNative ? _lin : _sip;
  SipEngine _engineForAccount(SipAccount a) =>
      a.usesNativeEngine ? _lin : _sip;

  // ---- diagnostics (v1.1) ----------------------------------------------------
  /// Per-account connection diagnostics — endpoint tried, transport state,
  /// last cause, last attempt time, recent log. Never again "Registering…"
  /// with no explanation.
  final Map<String, AccountDiagnostics> diagnostics = {};

  AccountDiagnostics _diagFor(String accountId, [SipAccount? account]) {
    final d = diagnostics.putIfAbsent(
      accountId,
      () => AccountDiagnostics(
          endpoint: account?.attemptedEndpoint ?? ''),
    );
    if (account != null) d.endpoint = account.attemptedEndpoint;
    return d;
  }

  void _diagLog(String accountId, String line) {
    _diagFor(accountId).addLine(line);
  }

  bool _ready = false;
  bool get ready => _ready;

  // ---- settings ------------------------------------------------------------
  bool darkMode = true;
  bool demoMode = false;
  bool dnd = false;
  bool autoAnswer = false;
  int autoAnswerDelay = 5;
  bool ringtoneEnabled = true;
  bool vibrationEnabled = true;
  bool speakerDefault = false;
  bool echoCancellation = true;
  bool noiseSuppression = true;
  bool pushEnabled = true;
  String preferredCodec = 'Opus';
  String stunServer = 'stun:stun.l.google.com:19302';
  String turnServer = '';
  String turnUsername = '';
  String selectedMicId = '';
  String selectedSpeakerId = '';
  List<MediaDeviceInfo> audioDevices = [];

  // ---- accounts ------------------------------------------------------------
  List<SipAccount> accounts = [];
  String? activeAccountId;
  final Map<String, RegState> regStates = {};
  final Map<String, String> regReasons = {};

  SipAccount? get activeAccount {
    if (activeAccountId == null) return null;
    for (final a in accounts) {
      if (a.id == activeAccountId) return a;
    }
    return null;
  }

  // ---- calls ---------------------------------------------------------------
  ActiveCall? currentCall;
  List<ActiveCall> heldCalls = [];

  /// True only while an attended transfer is in progress (hold → call the
  /// second party → complete). The "Complete transfer" button must only
  /// appear then — not for any held call (e.g. plain Hold / Add-call).
  bool transferInProgress = false;
  Timer? _demoTimer;
  Timer? _autoAnswerTimer;

  // ---- history / messages / contacts ---------------------------------------
  List<CallRecord> recents = [];
  List<ChatThread> threads = [];
  List<AppNotification> notifications = [];
  List<LocalContact> localContacts = [];
  List<phone.Contact> phoneContacts = [];
  List<String> blockedNumbers = [];
  List<RecordingEntry> recordings = [];

  // ---- voicemail -----------------------------------------------------------
  bool voicemailWaiting = false;
  int voicemailUnread = 0;
  String? voicemailAccountId;

  int get unreadNotifications =>
      notifications.where((n) => !n.read).length;
  int get missedCount =>
      recents.where((r) => r.direction == CallDirection.missed).length;

  // ---- lifecycle -----------------------------------------------------------
  bool _initializing = false;
  final Set<String> _registering = {};
  Timer? _clearCallTimer;

  @override
  void dispose() {
    _demoTimer?.cancel();
    _autoAnswerTimer?.cancel();
    _clearCallTimer?.cancel();
    super.dispose();
  }

  Future<void> init() async {
    // Never run twice at once (Shell's Retry button can re-run init).
    // And never leave the app on the loading spinner: even if a step
    // throws, _ready is set in finally so the UI appears with an error
    // state instead of spinning forever.
    if (_initializing) return;
    _initializing = true;
    try {
      await _loadAll();
      await _push.init();
      CallKitService.requestPermissions();
      CallKitService.onEvent.listen(_onCallKitEvent);
      await _requestMicPermission();
      if (demoMode) _seedDemoData();
      // Start every account that wants to register — but only ONE
      // native (UDP/TLS) account can be live at a time (single
      // LinphoneCore). Starting two left all but the last stuck on
      // "Registering…" forever, because each start cancelled the
      // previous account's timeout (audit S3). The first native account
      // starts; the rest wait on standby with the reason on the card.
      var nativeStarted = false;
      for (final account in accounts) {
        if (account.registerOnStartup) {
          final pw = await _readPassword(account.id);
          if (pw != null && pw.isNotEmpty) {
            if (account.usesNativeEngine && nativeStarted) {
              regStates[account.id] = RegState.standby;
              regReasons[account.id] =
                  'Only one UDP/TLS account can be live at a time — this account is on standby. Use Retry on its card to switch to it.';
              continue;
            }
            if (account.usesNativeEngine) nativeStarted = true;
            regStates[account.id] = RegState.registering;
            unawaited(_startAccountEngine(account, pw));
          } else {
            regStates[account.id] = RegState.failed;
            regReasons[account.id] =
                'No password saved on this device — edit the account and enter its password. Accounts and passwords do not sync between phone and PC.';
          }
        } else {
          regStates[account.id] = RegState.standby;
        }
      }
    } catch (e) {
      debugPrint('XCALL init error: $e');
    } finally {
      _ready = true;
      _initializing = false;
      notifyListeners();
    }
  }

  Future<void> _requestMicPermission() async {
    try {
      if (Platform.isAndroid || Platform.isIOS) {
        await Permission.microphone.request();
      }
    } catch (_) {}
  }

  // ---- persistence ---------------------------------------------------------
  Future<SharedPreferences> get _prefs async =>
      SharedPreferences.getInstance();

  Future<void> _loadAll() async {
    final p = await _prefs;
    // One key per try/catch: a single corrupt entry used to abort the
    // whole load, leaving every later list (recents, threads, contacts…)
    // empty in memory even though the data was still on disk.
    Future<void> loadKey(String key, void Function() apply) async {
      try {
        apply();
      } catch (e) {
        debugPrint('XCALL load error ($key): $e');
      }
    }

    await loadKey('xcall_accounts', () {
      final raw = p.getString('xcall_accounts');
      if (raw != null) {
        accounts = (jsonDecode(raw) as List)
            .map((e) => SipAccount.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      }
      activeAccountId =
          p.getString('xcall_active_account') ?? accounts.firstOrNull?.id;
    });
    await loadKey('xcall_settings', () {
      final s = p.getString('xcall_settings');
      if (s != null) {
        _applySettings(Map<String, dynamic>.from(jsonDecode(s) as Map));
      }
    });
    await loadKey('xcall_recents', () {
      final r = p.getString('xcall_recents');
      if (r != null) {
        recents = (jsonDecode(r) as List)
            .map((e) => CallRecord.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      }
    });
    await loadKey('xcall_threads', () {
      final t = p.getString('xcall_threads');
      if (t != null) {
        threads = (jsonDecode(t) as List)
            .map((e) => ChatThread.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      }
    });
    await loadKey('xcall_notifications', () {
      final n = p.getString('xcall_notifications');
      if (n != null) {
        notifications = (jsonDecode(n) as List)
            .map((e) => AppNotification.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      }
    });
    await loadKey('xcall_contacts', () {
      final c = p.getString('xcall_contacts');
      if (c != null) {
        localContacts = (jsonDecode(c) as List)
            .map((e) => LocalContact.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      }
      blockedNumbers = p.getStringList('xcall_blocked') ?? [];
    });
    await loadKey('xcall_recordings', () {
      final rec = p.getString('xcall_recordings');
      if (rec != null) {
        recordings = (jsonDecode(rec) as List)
            .map((e) => RecordingEntry.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      }
      voicemailWaiting = p.getBool('xcall_vm_waiting') ?? false;
      voicemailUnread = p.getInt('xcall_vm_unread') ?? 0;
    });
  }

  void _applySettings(Map<String, dynamic> s) {
    darkMode = s['darkMode'] is bool ? s['darkMode'] as bool : true;
    demoMode = s['demoMode'] is bool ? s['demoMode'] as bool : false;
    dnd = s['dnd'] is bool ? s['dnd'] as bool : false;
    autoAnswer = s['autoAnswer'] is bool ? s['autoAnswer'] as bool : false;
    // The auto-answer dropdown only offers 0/2/5/10/15 — an imported or
    // hand-edited value outside that list used to crash Settings on open.
    final delay = s['autoAnswerDelay'];
    autoAnswerDelay = delay is num
        ? [0, 2, 5, 10, 15].reduce(
            (a, b) => (delay - a).abs() < (delay - b).abs() ? a : b)
        : 5;
    ringtoneEnabled =
        s['ringtoneEnabled'] is bool ? s['ringtoneEnabled'] as bool : true;
    vibrationEnabled = s['vibrationEnabled'] is bool
        ? s['vibrationEnabled'] as bool
        : true;
    speakerDefault =
        s['speakerDefault'] is bool ? s['speakerDefault'] as bool : false;
    echoCancellation = s['echoCancellation'] is bool
        ? s['echoCancellation'] as bool
        : true;
    noiseSuppression = s['noiseSuppression'] is bool
        ? s['noiseSuppression'] as bool
        : true;
    pushEnabled =
        s['pushEnabled'] is bool ? s['pushEnabled'] as bool : true;
    const codecs = ['Opus', 'G.722', 'PCMU', 'PCMA', 'iLBC'];
    final codec = s['preferredCodec'];
    preferredCodec =
        codec is String && codecs.contains(codec) ? codec : 'Opus';
    stunServer = s['stunServer'] is String
        ? s['stunServer'] as String
        : 'stun:stun.l.google.com:19302';
    turnServer = s['turnServer'] is String ? s['turnServer'] as String : '';
    turnUsername =
        s['turnUsername'] is String ? s['turnUsername'] as String : '';
    selectedMicId =
        s['selectedMicId'] is String ? s['selectedMicId'] as String : '';
    selectedSpeakerId = s['selectedSpeakerId'] is String
        ? s['selectedSpeakerId'] as String
        : '';
  }

  Map<String, dynamic> _settingsJson() => {
        'darkMode': darkMode,
        'demoMode': demoMode,
        'dnd': dnd,
        'autoAnswer': autoAnswer,
        'autoAnswerDelay': autoAnswerDelay,
        'ringtoneEnabled': ringtoneEnabled,
        'vibrationEnabled': vibrationEnabled,
        'speakerDefault': speakerDefault,
        'echoCancellation': echoCancellation,
        'noiseSuppression': noiseSuppression,
        'pushEnabled': pushEnabled,
        'preferredCodec': preferredCodec,
        'stunServer': stunServer,
        'turnServer': turnServer,
        'turnUsername': turnUsername,
        'selectedMicId': selectedMicId,
        'selectedSpeakerId': selectedSpeakerId,
      };

  Future<void> _saveAll() async {
    final p = await _prefs;
    await p.setString(
        'xcall_accounts', jsonEncode(accounts.map((a) => a.toJson()).toList()));
    if (activeAccountId != null) {
      await p.setString('xcall_active_account', activeAccountId!);
    }
    await p.setString('xcall_settings', jsonEncode(_settingsJson()));
    await p.setString(
        'xcall_recents', jsonEncode(recents.map((r) => r.toJson()).toList()));
    await p.setString(
        'xcall_threads', jsonEncode(threads.map((t) => t.toJson()).toList()));
    await p.setString('xcall_notifications',
        jsonEncode(notifications.map((n) => n.toJson()).toList()));
    await p.setString('xcall_contacts',
        jsonEncode(localContacts.map((c) => c.toJson()).toList()));
    await p.setStringList('xcall_blocked', blockedNumbers);
    await p.setString('xcall_recordings',
        jsonEncode(recordings.map((r) => r.toJson()).toList()));
    await p.setBool('xcall_vm_waiting', voicemailWaiting);
    await p.setInt('xcall_vm_unread', voicemailUnread);
  }

  Future<void> saveSettings() async {
    await _saveAll();
    notifyListeners();
  }

  Future<String?> _readPassword(String accountId) async {
    try {
      return await _secure.read(key: 'xcall_pw_$accountId');
    } catch (_) {
      return null;
    }
  }

  /// Stores the password and verifies it round-trips. flutter_secure_storage
  /// can fail silently on some devices (Keystore errors are swallowed by
  /// the old code) — then every registration said "No password saved"
  /// and Retry looked dead. Now a failed store is reported at save time.
  Future<bool> _writePassword(String accountId, String password) async {
    try {
      if (password.isEmpty) {
        await _secure.delete(key: 'xcall_pw_$accountId');
      } else {
        await _secure.write(key: 'xcall_pw_$accountId', value: password);
      }
      final back = await _secure.read(key: 'xcall_pw_$accountId');
      return password.isEmpty ? back == null : back == password;
    } catch (_) {
      return false;
    }
  }

  // ---- accounts ------------------------------------------------------------
  /// Saves an account. Returns an error string when the save itself failed
  /// (e.g. the password could not be stored on this device), else null.
  Future<String?> addOrUpdateAccount(
      SipAccount account, String password) async {
    try {
      final idx = accounts.indexWhere((a) => a.id == account.id);
      if (idx >= 0) {
        accounts[idx] = account;
      } else {
        accounts.add(account);
      }
      activeAccountId ??= account.id;
      final stored = await _writePassword(account.id, password);
      if (!stored) {
        return 'Password could not be saved on this device (secure storage failed). The account is saved, but registration will fail until the password can be stored — try again, or restart the app.';
      }
      await _saveAll();
      if (account.registerOnStartup) {
        regStates[account.id] = RegState.registering;
        notifyListeners();
        await _startAccountEngine(account, password);
      }
      notifyListeners();
      return null;
    } catch (e) {
      return 'Could not save the account: $e';
    }
  }

  /// Route an account to its engine and start registration, logging the
  /// attempt in Diagnostics first. WSS/TCP → sip_ua; UDP/TLS → Linphone
  /// (Android via flutter_phone_lib, Windows via the xcall_linphone
  /// plugin wrapping the Linphone C API). Never throws: any failure is
  /// reported as a Failed state + reason on the card, so a fire-and-forget
  /// Retry tap can never die silently.
  /// [forceRegister] (audit S8) makes a WSS account register even when
  /// its "register on startup" flag is off — Test connection and Retry
  /// pass it; init() does not.
  Future<void> _startAccountEngine(SipAccount account, String password,
      {bool forceRegister = false}) async {
    try {
      // Do not switch the live native account while it is on a call:
      // the backends re-register in place when a call is live, which
      // would orphan the live call under the new account's id.
      if (account.usesNativeEngine) {
        final liveNative = _lin.activeAccountId;
        final nativeCallLive = currentCall?.isNative == true ||
            heldCalls.any((c) => c.isNative);
        if (liveNative != null &&
            liveNative != account.id &&
            nativeCallLive) {
          regStates[account.id] = RegState.failed;
          regReasons[account.id] =
              'Another UDP/TLS account is on a call right now — only one native account can be live at a time. End that call first, then Retry.';
          notifyListeners();
          return;
        }
      }
      final diag = _diagFor(account.id, account);
      diag.lastAttemptAt = DateTime.now();
      diag.transportState = '';
      _diagLog(account.id,
          'Registering via ${account.transport} → ${account.attemptedEndpoint}');
      // Stop the other engine's session for THIS account (transport changed).
      if (account.usesNativeEngine) {
        await _sip.stopAccount(account.id);
        await _lin.startAccount(account, password);
      } else {
        await _lin.stopAccount(account.id);
        await _sip.startAccount(
          account,
          password,
          echoCancellation: echoCancellation,
          noiseSuppression: noiseSuppression,
          forceRegister: forceRegister,
        );
      }
    } catch (e) {
      regStates[account.id] = RegState.failed;
      regReasons[account.id] = 'Registration failed: $e';
      _diagLog(account.id, 'ERROR: $e');
      notifyListeners();
    }
  }

  /// "Test connection" — (re)registers and waits up to 16s for a terminal
  /// result, then returns a human-readable outcome for the Diagnostics
  /// sheet. Never hangs: the engines fail at 15s by themselves.
  Future<String> testConnection(String accountId) async {
    final account =
        accounts.where((a) => a.id == accountId).firstOrNull;
    if (account == null) return 'Account no longer exists.';
    final pw = await _readPassword(accountId);
    if (pw == null || pw.isEmpty) {
      return 'No password saved on this device — edit the account and enter its password. Accounts and passwords do not sync between phone and PC.';
    }
    regStates[accountId] = RegState.registering;
    regReasons[accountId] = 'Testing…';
    notifyListeners();
    try {
      await _startAccountEngine(account, pw, forceRegister: true);
    } catch (e) {
      return 'Registration failed: $e';
    }
    for (var i = 0; i < 32; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      final s = regStates[accountId];
      if (s != RegState.registering) {
        if (s == RegState.registered) {
          return 'Registered ✓ via ${account.transport} (${account.attemptedEndpoint})';
        }
        // An empty reason is not a reason (audit F7): the Diagnostics
        // sheet used to show a blank result when the engine stored ''.
        final reason = regReasons[accountId];
        return reason != null && reason.isNotEmpty
            ? reason
            : 'Registration failed — see Diagnostics for the reason.';
      }
    }
    return 'Still registering after 16s — see Diagnostics (the 15s timeout should have fired; if this persists, report it).';
  }

  /// Update account fields WITHOUT touching the stored password
  /// (used by the forwarding dialog and by account edits where the
  /// password field was left blank). Re-registers with the stored password.
  /// Returns an error string when the save itself failed, else null.
  Future<String?> addOrUpdateAccountKeepPassword(SipAccount account) async {
    try {
      final idx = accounts.indexWhere((a) => a.id == account.id);
      if (idx >= 0) {
        accounts[idx] = account;
      } else {
        accounts.add(account);
      }
      activeAccountId ??= account.id;
      await _saveAll();
      if (account.registerOnStartup) {
        final pw = await _readPassword(account.id);
        if (pw != null && pw.isNotEmpty) {
          regStates[account.id] = RegState.registering;
          notifyListeners();
          await _startAccountEngine(account, pw);
        }
      }
      notifyListeners();
      return null;
    } catch (e) {
      return 'Could not save the account: $e';
    }
  }

  Future<void> deleteAccount(String accountId) async {
    try {
      await _sip.stopAccount(accountId);
      await _lin.stopAccount(accountId);
    } catch (_) {}
    accounts.removeWhere((a) => a.id == accountId);
    await _writePassword(accountId, '');
    regStates.remove(accountId);
    regReasons.remove(accountId);
    diagnostics.remove(accountId);
    // A deleted account must not leave a live call screen behind.
    if (currentCall?.accountId == accountId) {
      _clearCallTimer?.cancel();
      currentCall = null;
    }
    heldCalls.removeWhere((c) => c.accountId == accountId);
    if (activeAccountId == accountId) {
      activeAccountId = accounts.firstOrNull?.id;
    }
    await _saveAll();
    notifyListeners();
  }

  Future<void> setActiveAccount(String accountId) async {
    activeAccountId = accountId;
    await _saveAll();
    notifyListeners();
  }

  Future<void> reregisterAccount(String accountId) async {
    // Guard against a second Retry tap while one is in flight, and never
    // throw: this is called fire-and-forget from the account card, so an
    // exception here used to vanish and the button looked dead.
    if (!_registering.add(accountId)) return;
    try {
      final account =
          accounts.where((a) => a.id == accountId).firstOrNull;
      if (account == null) return;
      final pw = await _readPassword(accountId);
      if (pw == null || pw.isEmpty) {
        regStates[accountId] = RegState.failed;
        regReasons[accountId] =
            'No password saved on this device — edit the account and enter its password. Accounts and passwords do not sync between phone and PC.';
        _diagLog(accountId,
            'Retry: no password stored on this device — nothing to register with.');
        notifyListeners();
        return;
      }
      regStates[accountId] = RegState.registering;
      regReasons[accountId] = '';
      notifyListeners();
      await _startAccountEngine(account, pw, forceRegister: true);
    } catch (e) {
      regStates[accountId] = RegState.failed;
      regReasons[accountId] = 'Registration failed: $e';
      _diagLog(accountId, 'Retry ERROR: $e');
      notifyListeners();
    } finally {
      _registering.remove(accountId);
    }
  }

  Future<void> unregisterAccount(String accountId) async {
    try {
      await _sip.stopAccount(accountId);
      await _lin.stopAccount(accountId);
    } catch (_) {}
    regStates[accountId] = RegState.unregistered;
    regReasons[accountId] = '';
    notifyListeners();
  }

  // ---- SIP callbacks -------------------------------------------------------
  void _onRegistration(String accountId, RegState state, String reason) {
    regStates[accountId] = state;
    regReasons[accountId] = reason;
    final diag = _diagFor(accountId);
    diag.lastCause = reason;
    if (reason.isNotEmpty) {
      final short = reason.length > 180 ? '${reason.substring(0, 180)}…' : reason;
      _diagLog(accountId, '${state.name.toUpperCase()}: $short');
    } else {
      _diagLog(accountId, state.name.toUpperCase());
    }
    notifyListeners();
  }

  void _onTransport(String accountId, String info) {
    final diag = _diagFor(accountId);
    diag.transportState = info;
    _diagLog(accountId, info);
    notifyListeners();
  }

  void _onIncomingCall(ActiveCall call) {
    if (blockedNumbers.contains(call.remoteNumber)) {
      _engineFor(call).hangupCall(call);
      _addRecent(call, CallDirection.missed, note: 'Blocked');
      _notify('Blocked call', 'Blocked incoming call from ${call.displayName}');
      return;
    }
    if (dnd) {
      _engineFor(call).hangupCall(call);
      _addRecent(call, CallDirection.missed, note: 'Do Not Disturb');
      _notify('Missed call', 'Missed call from ${call.displayName} (DND on)');
      unawaited(_push.showMissedCall(call.displayName));
      return;
    }
    // A second incoming call while one is already live used to orphan
    // the first (audit F10): its CallKit UI was never dismissed and its
    // auto-answer timer kept running. Busy-signal the new one instead.
    if (currentCall != null &&
        currentCall!.state != ActiveCallState.ended &&
        currentCall!.state != ActiveCallState.failed) {
      _engineFor(call).hangupCall(call);
      _addRecent(call, CallDirection.missed,
          note: 'Busy — already on a call');
      _notify('Missed call',
          'Missed call from ${call.displayName} (busy on another call)');
      return;
    }
    currentCall = call;
    if (vibrationEnabled) {
      try {
        HapticFeedback.vibrate();
      } catch (_) {}
    }
    // Native (Linphone) calls already show through Android Telecom — do
    // NOT also push them through CallKit, or the user gets two native UIs.
    if (!call.isNative) {
      unawaited(CallKitService.showIncoming(
        id: call.callKitId ?? call.id,
        name: call.displayName,
        handle: call.remoteNumber,
      ));
    }
    notifyListeners();
    if (autoAnswer) {
      _autoAnswerTimer?.cancel();
      _autoAnswerTimer = Timer(Duration(seconds: autoAnswerDelay), () {
        if (currentCall == call) answerCurrent();
      });
    }
  }

  void _onCallState(ActiveCall call) {
    if (call.state == ActiveCallState.connected && currentCall?.id == call.id) {
      if (call.callKitId != null) {
        unawaited(CallKitService.setConnected(call.callKitId!));
      }
      if (speakerDefault && !call.speaker) {
        unawaited(_engineFor(call).setSpeaker(call, true));
      }
    }
    if (call.state == ActiveCallState.ended ||
        call.state == ActiveCallState.failed) {
      transferInProgress = false;
      if (currentCall?.id == call.id) {
        final wasIncoming = call.direction == CallDirection.incoming;
        final wasConnected = call.connectedAt != null;
        final dir = wasIncoming
            ? (wasConnected ? CallDirection.incoming : CallDirection.missed)
            : CallDirection.outgoing;
        _addRecent(call, dir);
        if (wasIncoming && !wasConnected) {
          _notify('Missed call', 'Missed call from ${call.displayName}');
          unawaited(_push.showMissedCall(call.displayName));
        }
        if (call.callKitId != null) {
          unawaited(CallKitService.endCall(call.callKitId!));
        }
        if (call.recording) unawaited(stopRecording(call));
        if (heldCalls.isNotEmpty) {
          // Restore the held call AND unhold it (audit F11): the old
          // code put it back on screen still on hold, with no way to
          // resume it from the UI.
          final restored = heldCalls.removeLast();
          currentCall = restored;
          unawaited(_engineFor(restored).holdCall(restored, false));
          if (restored.callKitId != null) {
            unawaited(CallKitService.setConnected(restored.callKitId!));
          }
        } else {
          // Keep the ended call on screen for a few seconds so the user
          // actually sees "Call ended" / "Call failed — <reason>" instead
          // of the screen vanishing with no explanation.
          final endedId = call.id;
          _clearCallTimer?.cancel();
          _clearCallTimer = Timer(const Duration(milliseconds: 3500), () {
            if (currentCall?.id == endedId) currentCall = null;
            notifyListeners();
          });
        }
      } else {
        heldCalls.removeWhere((c) => c.id == call.id);
      }
    }
    if (currentCall?.id != call.id &&
        call.state != ActiveCallState.ended &&
        call.state != ActiveCallState.failed) {
      // A second (held / add-call) leg.
      if (!heldCalls.any((c) => c.id == call.id)) heldCalls.add(call);
    }
    notifyListeners();
  }

  void _onSipMessage(String accountId, String from, String body) {
    if (body.isEmpty) return;
    _receiveMessage(from, body);
  }

  void _onMwi(String accountId, bool hasVoicemail, int unread) {
    voicemailWaiting = hasVoicemail;
    voicemailUnread = unread;
    voicemailAccountId = accountId;
    if (hasVoicemail) {
      _notify('Voicemail', unread > 0
          ? 'You have $unread new voicemail message(s)'
          : 'You have new voicemail');
    }
    unawaited(_saveAll());
    notifyListeners();
  }

  void _onCallKitEvent(event) {
    if (event == null) return;
    final type = event.runtimeType.toString();
    final id = _callKitIdOf(event);
    // CallKit events must act on THEIR call (audit S10): a stale/late
    // Decline for a previous call used to hang up the NEW current call.
    // Ignore the event when its id names a different call than the one
    // on screen; events with no id keep the old behaviour.
    if (id != null &&
        currentCall?.callKitId != null &&
        currentCall!.callKitId != id) {
      return;
    }
    if (type.contains('Accept')) {
      if (currentCall != null) answerCurrent();
    } else if (type.contains('Decline') || type.contains('Ended')) {
      if (currentCall != null) declineCurrent();
    } else if (type.contains('Timeout')) {
      if (currentCall != null &&
          currentCall!.direction == CallDirection.incoming &&
          currentCall!.connectedAt == null) {
        declineCurrent();
      }
    }
  }

  String? _callKitIdOf(dynamic event) {
    try {
      final fromParams = event.callKitParams?.id as String?;
      if (fromParams != null) return fromParams;
    } catch (_) {}
    // CallEventActionCallTimeout carries only an `id` field.
    try {
      return event.id as String?;
    } catch (_) {
      return null;
    }
  }

  void _onIncomingPush(String name, String number, String callId) {
    if (!pushEnabled) return;
    // The push used to ignore blocked/DND and overwrite a live call
    // with a demo object (audit F9): the real INVITE then created a
    // second ActiveCall for the same call and the demo one was never
    // ended. Apply the same gates as a real incoming call, and never
    // replace a live call on screen.
    if (blockedNumbers.contains(number) ||
        blockedNumbers.contains(canonicalNumber(number))) {
      return;
    }
    if (dnd) return;
    if (currentCall != null &&
        currentCall!.state != ActiveCallState.ended &&
        currentCall!.state != ActiveCallState.failed) {
      return;
    }
    // A real FCM push for a SIP call arrives before the SIP INVITE (the
    // gateway sends it). We show the CallKit/in-app screen immediately;
    // the SIP leg joins when the INVITE lands. In demo / test mode there
    // is no SIP leg, so we simulate the whole call.
    final demo = _sip.createDemoIncoming(name, number);
    currentCall = demo;
    unawaited(CallKitService.showIncoming(
      id: demo.callKitId ?? demo.id,
      name: name,
      handle: number,
    ));
    _notify('Incoming call (push)', '$name is calling via push');
    notifyListeners();
  }

  /// A SIP MESSAGE the native engine later reports as failed delivery
  /// (audit F3): flip the matching outgoing message from "sent" to
  /// "failed" instead of leaving it marked Sent forever.
  void _onMessageFailed(String accountId, String target, String reason) {
    final canon = canonicalNumber(target);
    ChatMsg? latest;
    for (final t in threads) {
      if (canonicalNumber(t.peer) != canon) continue;
      for (final m in t.messages) {
        if (m.outgoing &&
            (m.status == MsgStatus.sent || m.status == MsgStatus.sending)) {
          latest = m;
        }
      }
    }
    if (latest != null) {
      latest.status = MsgStatus.failed;
      _diagLog(accountId, 'SIP MESSAGE to $target failed: $reason');
      unawaited(_saveAll());
      notifyListeners();
    }
  }

  // ---- outgoing / in-call actions ------------------------------------------
  /// Returns an error string when the call cannot be placed, else null.
  /// [account] forces the call onto a specific account — used by
  /// attended transfer / add-call so the second leg goes out on the
  /// first call's account, not the active one (audit F12: a cross-engine
  /// second leg silently failed the transfer).
  Future<String?> dial(String number,
      {bool video = false, SipAccount? onAccount}) async {
    final target = number.trim();
    if (target.isEmpty) return 'Enter a number first.';
    if (demoMode && accounts.isEmpty) {
      final out = ActiveCall(
        id: 'demo-out-${_uuid.v4()}',
        remoteNumber: target,
        remoteName: _nameFor(target),
        direction: CallDirection.outgoing,
        accountId: null,
        isDemo: true,
        isVideo: video,
      );
      currentCall = out;
      notifyListeners();
      Timer(const Duration(seconds: 2), () {
        if (currentCall == out) {
          out.state = ActiveCallState.connected;
          out.connectedAt = DateTime.now();
          notifyListeners();
        }
      });
      return null;
    }
    final account = onAccount ?? activeAccount ?? accounts.firstOrNull;
    if (account == null) return 'Add a SIP account first (Settings → Accounts).';
    if (video && account.usesNativeEngine) {
      // Native Linphone calls are audio-only (audit F8): the old code
      // silently placed an audio call when the user asked for video.
      return 'Video calls are not supported on UDP/TLS accounts (the native Linphone engine is audio-only). Place an audio call, or use a WSS account for video.';
    }
    if (regStates[account.id] != RegState.registered) {
      return 'Account ${account.username} is not registered (${regStates[account.id]?.label ?? 'unknown'}). Check Settings → Accounts.';
    }
    ActiveCall? call;
    try {
      call = await _engineForAccount(account)
          .makeCall(account.id, target, video: video);
    } catch (e) {
      return 'Could not place the call: $e';
    }
    if (call == null) return 'Could not place the call — not connected to the server.';
    _clearCallTimer?.cancel();
    currentCall = call;
    if (!call.isNative) {
      unawaited(CallKitService.showOutgoing(
        id: call.callKitId ?? call.id,
        name: _nameFor(target) ?? target,
        handle: target,
      ));
    }
    notifyListeners();
    return null;
  }

  Future<void> answerCurrent() async {
    final call = currentCall;
    if (call == null) return;
    _autoAnswerTimer?.cancel();
    await _engineFor(call).answerCall(call);
    if (call.isDemo) {
      call.state = ActiveCallState.connected;
      call.connectedAt = DateTime.now();
    }
    notifyListeners();
  }

  Future<void> declineCurrent() async {
    final call = currentCall;
    if (call == null) return;
    _autoAnswerTimer?.cancel();
    // For demo calls the SIP callback records the missed call + notifies.
    await _engineFor(call).hangupCall(call);
    notifyListeners();
  }

  Future<void> endCurrent() async {
    final call = currentCall;
    if (call == null) return;
    // For demo calls the SIP callback records the recent + restores a held call.
    await _engineFor(call).hangupCall(call);
    notifyListeners();
  }

  Future<void> toggleMute() async {
    final call = currentCall;
    if (call == null) return;
    // The engine sets the state only when the native call succeeds
    // (audit F4): on failure the toggle stays as it was, and the
    // Diagnostics log names the cause instead of showing "muted" while
    // the mic is live.
    final ok = await _engineFor(call).muteCall(call, !call.muted);
    if (!ok) {
      _diagLog(call.accountId ?? '',
          'Mute failed — the engine did not accept it.');
    }
    notifyListeners();
  }

  Future<void> toggleHold() async {
    final call = currentCall;
    if (call == null) return;
    final ok = await _engineFor(call).holdCall(call, !call.held);
    if (!ok) {
      _diagLog(call.accountId ?? '',
          'Hold failed — the engine did not accept it.');
    }
    notifyListeners();
  }

  Future<void> toggleSpeaker() async {
    final call = currentCall;
    if (call == null) return;
    final ok = await _engineFor(call).setSpeaker(call, !call.speaker);
    if (!ok) {
      _diagLog(call.accountId ?? '',
          'Speaker switch failed — the engine did not accept it.');
    }
    notifyListeners();
  }

  void sendDtmf(String tone) {
    final call = currentCall;
    if (call == null) return;
    unawaited(_engineFor(call).sendDtmf(call, tone));
  }

  Future<String?> blindTransfer(String target) async {
    final call = currentCall;
    if (call == null) return 'No active call.';
    if (call.isDemo) return 'Transfer needs a real SIP call (demo call).';
    if (target.trim().isEmpty) return 'Enter a number to transfer to.';
    // The engine reports whether the REFER was actually issued (audit
    // F2): the old void version always returned success.
    final ok = await _engineFor(call).blindTransfer(call, target);
    return ok
        ? null
        : 'Transfer failed — the engine did not accept it (see Diagnostics).';
  }

  /// Attended transfer: hold the current call, call the target, then
  /// transfer the first call to the second party.
  Future<String?> startAttendedTransfer(String target) async {
    final call = currentCall;
    if (call == null) return 'No active call.';
    if (call.isDemo) return 'Transfer needs a real SIP call (demo call).';
    if (target.trim().isEmpty) return 'Enter a number to transfer to.';
    await _engineFor(call).holdCall(call, true);
    transferInProgress = true;
    notifyListeners();
    // The second leg goes out on the FIRST call's account (audit F12),
    // not the active account — a cross-engine second leg could never
    // complete the transfer.
    final firstAccount =
        accounts.where((a) => a.id == call.accountId).firstOrNull;
    final err = await dial(target, onAccount: firstAccount);
    if (err != null) transferInProgress = false;
    return err;
  }

  Future<String?> completeAttendedTransfer() async {
    if (heldCalls.isEmpty || currentCall == null) {
      return 'No held call to transfer.';
    }
    final first = heldCalls.first;
    final second = currentCall!;
    // Both legs must share an account (audit F12/R3): a transfer
    // across engines/accounts silently did nothing.
    if (first.accountId != second.accountId) {
      transferInProgress = false;
      return 'Cannot transfer — the held call and the current call are on different accounts.';
    }
    try {
      bool ok;
      if (first.isNative) {
        ok = await _lin.completeAttendedTransfer(first, second);
      } else {
        ok = await _sip.blindTransfer(first, second.remoteNumber);
      }
      if (!ok) {
        return 'Transfer failed — the engine did not accept it (see Diagnostics).';
      }
    } finally {
      transferInProgress = false;
    }
    return null;
  }

  /// Add a second call (call waiting): hold the current one, dial the new.
  Future<String?> addCall(String target) async {
    final call = currentCall;
    if (call == null) return 'No active call.';
    if (call.isDemo) return 'Add call needs a real SIP call (demo call).';
    await _engineFor(call).holdCall(call, true);
    heldCalls.add(call);
    // Second leg on the first call's account (audit F12).
    final firstAccount =
        accounts.where((a) => a.id == call.accountId).firstOrNull;
    final err = await dial(target, onAccount: firstAccount);
    if (err != null) {
      heldCalls.remove(call);
      await _engineFor(call).holdCall(call, false);
    }
    return err;
  }

  void swapCalls() {
    if (heldCalls.isEmpty || currentCall == null) return;
    final other = heldCalls.removeLast();
    unawaited(_engineFor(currentCall!).holdCall(currentCall!, true));
    heldCalls.add(currentCall!);
    currentCall = other;
    unawaited(_engineFor(other).holdCall(other, false));
    notifyListeners();
  }

  // ---- recording (microphone only in v1 — see README) -----------------------
  final AudioRecorder _recorder = AudioRecorder();

  Future<String?> toggleRecording() async {
    final call = currentCall;
    if (call == null) return 'No active call.';
    if (call.recording) {
      await stopRecording(call);
      return null;
    }
    try {
      final ok = await _recorder.hasPermission();
      if (!ok) return 'Microphone permission denied — recording unavailable.';
      final dir = await getApplicationDocumentsDirectory();
      final path =
          '${dir.path}/xcall_rec_${DateTime.now().millisecondsSinceEpoch}.m4a';
      await _recorder.start(
        const RecordConfig(encoder: AudioEncoder.aacLc, numChannels: 1),
        path: path,
      );
      call.recording = true;
      notifyListeners();
      return null;
    } catch (e) {
      return 'Recording failed to start: $e';
    }
  }

  Future<void> stopRecording([ActiveCall? forCall]) async {
    final call = forCall ?? currentCall;
    try {
      final path = await _recorder.stop();
      if (path != null && call != null) {
        recordings.insert(
            0, RecordingEntry(path: path, time: DateTime.now(), peer: call.displayName));
        call.recording = false;
        await _saveAll();
      }
    } catch (_) {}
    notifyListeners();
  }

  // ---- recents ---------------------------------------------------------------
  void _addRecent(ActiveCall call, CallDirection dir, {String? note}) {
    recents.insert(
      0,
      CallRecord(
        number: call.remoteNumber,
        name: call.displayName == call.remoteNumber ? null : call.displayName,
        direction: dir,
        time: DateTime.now(),
        durationSeconds: call.durationSeconds,
        accountId: call.accountId,
        note: note,
      ),
    );
    if (recents.length > 500) recents = recents.sublist(0, 500);
    unawaited(_saveAll());
  }

  Future<void> deleteRecent(String id) async {
    recents.removeWhere((r) => r.id == id);
    await _saveAll();
    notifyListeners();
  }

  Future<void> clearRecents() async {
    recents.clear();
    await _saveAll();
    notifyListeners();
  }

  Future<String> exportHistory() async {
    final buf = StringBuffer('time,direction,number,name,duration_seconds,account\n');
    for (final r in recents) {
      buf.writeln(
          '${r.time.toIso8601String()},${r.direction.name},"${r.number}","${r.name ?? ''}",${r.durationSeconds},${r.accountId ?? ''}');
    }
    final dir = await getApplicationDocumentsDirectory();
    final file = File('${dir.path}/xcall_call_history.csv');
    await file.writeAsString(buf.toString());
    return file.path;
  }

  // ---- messaging (SIP MESSAGE) ----------------------------------------------
  ChatThread _threadFor(String peer) {
    final canon = canonicalNumber(peer);
    for (final t in threads) {
      if (canonicalNumber(t.peer) == canon) return t;
    }
    final t = ChatThread(peer: peer, peerName: _nameFor(peer));
    threads.insert(0, t);
    return t;
  }

  /// Find the thread for a peer, or null (used by the conversation screen
  /// so a thread is not created just by looking).
  ChatThread? findThread(String peer) {
    final canon = canonicalNumber(peer);
    for (final t in threads) {
      if (canonicalNumber(t.peer) == canon) return t;
    }
    return null;
  }

  Future<void> deleteMessage(String threadId, String msgId) async {
    for (final t in threads) {
      if (t.id == threadId) t.messages.removeWhere((m) => m.id == msgId);
    }
    await _saveAll();
    notifyListeners();
  }

  void _receiveMessage(String from, String body) {
    final thread = _threadFor(from);
    thread.messages.add(ChatMsg(body: body, outgoing: false, time: DateTime.now()));
    thread.unread++;
    _notify('Message from ${_nameFor(from) ?? from}', body);
    unawaited(_saveAll());
    notifyListeners();
  }

  Future<String?> sendMessage(String peer, String body) async {
    final thread = _threadFor(peer);
    final msg = ChatMsg(
        body: body, outgoing: true, time: DateTime.now(), status: MsgStatus.sending);
    thread.messages.add(msg);
    notifyListeners();
    final account = activeAccount ?? accounts.firstOrNull;
    if (account == null || regStates[account.id] != RegState.registered) {
      msg.status = MsgStatus.failed;
      await _saveAll();
      notifyListeners();
      return 'No registered SIP account — message saved as failed. SIP MESSAGE needs a server that supports it.';
    }
    if (account.usesNativeEngine) {
      // Windows native engine CAN send SIP MESSAGE (Linphone chat room);
      // Android's flutter_phone_lib exposes no messaging API.
      if (Platform.isWindows) {
        final ok = await _lin.sendSipMessage(account.id, peer, body);
        msg.status = ok ? MsgStatus.sent : MsgStatus.failed;
        await _saveAll();
        notifyListeners();
        return ok
            ? null
            : 'The Windows Linphone engine did not accept the SIP MESSAGE.';
      }
      msg.status = MsgStatus.failed;
      await _saveAll();
      notifyListeners();
      return 'SIP MESSAGE is not available on UDP/TLS accounts on Android (the Linphone plugin has no messaging API) — use a WSS account for SMS, or the Windows app.';
    }
    final ok = await _sip.sendSipMessage(account.id, peer, body);
    msg.status = ok ? MsgStatus.sent : MsgStatus.failed;
    await _saveAll();
    notifyListeners();
    return ok
        ? null
        : 'Server did not accept the SIP MESSAGE. Your provider may not support SIP MESSAGE.';
  }

  void markThreadRead(String threadId) {
    for (final t in threads) {
      if (t.id == threadId) t.unread = 0;
    }
    unawaited(_saveAll());
    notifyListeners();
  }

  int get unreadMessages =>
      threads.fold<int>(0, (sum, t) => sum + t.unread);

  // ---- voicemail ---------------------------------------------------------------
  Future<String?> dialVoicemail() async {
    final account = activeAccount ?? accounts.firstOrNull;
    if (account == null) return 'Add a SIP account first.';
    final vm = account.voicemailNumber.trim();
    if (vm.isEmpty) {
      return 'No voicemail number set for this account. Set it in Settings → Accounts → edit.';
    }
    return dial(vm);
  }

  void clearVoicemailFlag() {
    voicemailWaiting = false;
    voicemailUnread = 0;
    unawaited(_saveAll());
    notifyListeners();
  }

  // ---- contacts / favorites / blocking -----------------------------------------
  /// Canonical form for comparing phone numbers: the same person reached
  /// as +8801711…, 8801711… and 01711… is one person. Without this,
  /// messages opened from Contacts showed an empty thread while the
  /// history sat under a differently-formatted peer.
  static String canonicalNumber(String number) {
    final digits = number.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.length == 13 && digits.startsWith('880')) {
      return '0${digits.substring(3)}';
    }
    return digits;
  }

  String? _nameFor(String number) {
    final clean = canonicalNumber(number);
    for (final c in localContacts) {
      if (canonicalNumber(c.number) == clean) return c.name;
    }
    for (final c in phoneContacts) {
      final phones = c.phones.map((p) => canonicalNumber(p.number));
      if (phones.contains(clean)) return c.displayName;
    }
    return null;
  }

  Future<void> loadPhoneContacts() async {
    phoneContactsDenied = false;
    try {
      if (!(Platform.isAndroid || Platform.isIOS)) return;
      final status = await Permission.contacts.request();
      if (!status.isGranted) {
        phoneContactsDenied = true;
        notifyListeners();
        return;
      }
      phoneContacts = await phone.FlutterContacts.getAll(
        properties: {phone.ContactProperty.name, phone.ContactProperty.phone},
      );
      notifyListeners();
    } catch (_) {}
  }

  /// True when the user denied the contacts permission (so the UI can say
  /// "permission denied" instead of the misleading "no contacts loaded").
  bool phoneContactsDenied = false;

  Future<void> addLocalContact(String name, String number) async {
    localContacts.add(LocalContact(name: name, number: number));
    await _saveAll();
    notifyListeners();
  }

  Future<void> toggleFavorite(String contactId) async {
    for (final c in localContacts) {
      if (c.id == contactId) c.favorite = !c.favorite;
    }
    await _saveAll();
    notifyListeners();
  }

  Future<void> deleteLocalContact(String contactId) async {
    localContacts.removeWhere((c) => c.id == contactId);
    await _saveAll();
    notifyListeners();
  }

  Future<void> blockNumber(String number) async {
    if (!blockedNumbers.contains(number)) blockedNumbers.add(number);
    await _saveAll();
    notifyListeners();
  }

  Future<void> unblockNumber(String number) async {
    blockedNumbers.remove(number);
    await _saveAll();
    notifyListeners();
  }

  // ---- notifications centre ------------------------------------------------------
  void _notify(String title, String body, {String kind = 'info'}) {
    notifications.insert(
        0, AppNotification(title: title, body: body, time: DateTime.now(), kind: kind));
    if (notifications.length > 200) {
      notifications = notifications.sublist(0, 200);
    }
    unawaited(_saveAll());
  }

  Future<void> markAllNotificationsRead() async {
    for (final n in notifications) {
      n.read = true;
    }
    await _saveAll();
    notifyListeners();
  }

  Future<void> clearNotifications() async {
    notifications.clear();
    await _saveAll();
    notifyListeners();
  }

  // ---- audio devices (Windows mic/speaker picker) --------------------------------
  Future<void> refreshAudioDevices() async {
    try {
      audioDevices = await navigator.mediaDevices.enumerateDevices();
      notifyListeners();
    } catch (_) {}
  }

  Future<void> deleteRecording(String path) async {
    recordings.removeWhere((r) => r.path == path);
    try {
      await File(path).delete();
    } catch (_) {}
    await _saveAll();
    notifyListeners();
  }

  // ---- demo mode -------------------------------------------------------------------
  void setDemoMode(bool on) {
    demoMode = on;
    _demoTimer?.cancel();
    if (on) {
      _seedDemoData();
      _demoTimer = Timer(const Duration(seconds: 5), () {
        if (demoMode && currentCall == null) demoIncomingCall();
      });
    }
    unawaited(_saveAll());
    notifyListeners();
  }

  void _seedDemoData() {
    if (localContacts.isEmpty) {
      localContacts = [
        LocalContact(name: 'Sarah Ahmed', number: '+880 1711-234567', favorite: true),
        LocalContact(name: 'Tanvir Hasan', number: '+880 1812-345678', favorite: true),
        LocalContact(name: 'Rafi Office', number: '1001', favorite: false),
        LocalContact(name: 'Support Desk', number: '2002', favorite: false),
      ];
    }
    if (recents.isEmpty) {
      final now = DateTime.now();
      recents = [
        CallRecord(number: '+880 1711-234567', name: 'Sarah Ahmed', direction: CallDirection.incoming, time: now.subtract(const Duration(minutes: 12)), durationSeconds: 184),
        CallRecord(number: '1001', name: "Rafi Office", direction: CallDirection.outgoing, time: now.subtract(const Duration(hours: 2)), durationSeconds: 62),
        CallRecord(number: '+880 1812-345678', name: 'Tanvir Hasan', direction: CallDirection.missed, time: now.subtract(const Duration(hours: 5))),
        CallRecord(number: '2002', name: 'Support Desk', direction: CallDirection.outgoing, time: now.subtract(const Duration(days: 1)), durationSeconds: 301),
      ];
    }
    if (threads.isEmpty) {
      threads = [
        ChatThread(peer: '+880 1711-234567', peerName: 'Sarah Ahmed', messages: [
          ChatMsg(body: 'Hi! Are we still on for the call at 5?', outgoing: false, time: DateTime.now().subtract(const Duration(minutes: 40))),
          ChatMsg(body: 'Yes, I will call you from XCALL.', outgoing: true, time: DateTime.now().subtract(const Duration(minutes: 38))),
        ]),
      ];
    }
    unawaited(_saveAll());
  }

  void demoIncomingCall() {
    if (currentCall != null) return;
    final call = _sip.createDemoIncoming('Sarah Ahmed', '+880 1711-234567');
    currentCall = call;
    unawaited(CallKitService.showIncoming(
      id: call.callKitId ?? call.id,
      name: call.displayName,
      handle: call.remoteNumber,
    ));
    notifyListeners();
  }

  void demoIncomingSms() {
    _receiveMessage('+880 1711-234567',
        'Demo SMS: this is how an incoming SIP MESSAGE looks in XCALL.');
  }

  void demoPushCall() {
    _push.simulatePushIncoming();
  }

  // ---- backup / export / QR ----------------------------------------------------------
  /// Accounts + settings + contacts + recents as JSON. Passwords are NEVER
  /// included — after import, each account needs its password re-entered.
  String exportBackupJson() {
    return const JsonEncoder.withIndent('  ').convert({
      'app': 'XCALL',
      'version': 1,
      'exportedAt': DateTime.now().toIso8601String(),
      'note': 'Passwords are NOT included in this backup.',
      'accounts': accounts.map((a) => a.toJson()).toList(),
      'settings': _settingsJson(),
      'contacts': localContacts.map((c) => c.toJson()).toList(),
      'blocked': blockedNumbers,
    });
  }

  String accountQrJson(SipAccount a) {
    // Non-secret fields only — never the password.
    return jsonEncode({
      'app': 'XCALL',
      'displayName': a.displayName,
      'username': a.username,
      'domain': a.domain,
      'port': a.port,
      'wsUrl': a.effectiveWsUrl,
      'transport': a.transport,
      'stunServer': a.stunServer,
    });
  }

  Future<String?> importBackupJson(String raw) async {
    try {
      final data = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      final list = (data['accounts'] as List?) ?? [];
      final importedIds = <String>[];
      for (final item in list) {
        final acc = SipAccount.fromJson(Map<String, dynamic>.from(item as Map));
        final idx = accounts.indexWhere((a) => a.id == acc.id);
        if (idx >= 0) {
          accounts[idx] = acc;
        } else {
          accounts.add(acc);
        }
        importedIds.add(acc.id);
      }
      if (data['settings'] is Map) {
        _applySettings(Map<String, dynamic>.from(data['settings'] as Map));
      }
      if (data['contacts'] is List) {
        for (final item in data['contacts'] as List) {
          final c = LocalContact.fromJson(Map<String, dynamic>.from(item as Map));
          if (!localContacts.any((e) => e.number == c.number)) {
            localContacts.add(c);
          }
        }
      }
      if (data['blocked'] is List) {
        blockedNumbers = (data['blocked'] as List).map((e) => '$e').toList();
      }
      activeAccountId ??= accounts.firstOrNull?.id;
      await _saveAll();
      // Imported accounts used to sit at "Unknown" until restart or a
      // manual Retry each. Start registration now for every imported
      // account that has a stored password on this device — but only
      // ONE native (UDP/TLS) account can be live at a time (audit S3).
      var nativeStarted = _lin.activeAccountId != null;
      for (final id in importedIds) {
        final acc = accounts.where((a) => a.id == id).firstOrNull;
        if (acc == null) continue;
        if (!acc.registerOnStartup) {
          regStates[id] = RegState.standby;
          continue;
        }
        if (acc.usesNativeEngine && nativeStarted) {
          regStates[id] = RegState.standby;
          regReasons[id] =
              'Only one UDP/TLS account can be live at a time — this account is on standby. Use Retry on its card to switch to it.';
          continue;
        }
        final pw = await _readPassword(id);
        if (pw != null && pw.isNotEmpty) {
          if (acc.usesNativeEngine) nativeStarted = true;
          regStates[id] = RegState.registering;
          unawaited(_startAccountEngine(acc, pw));
        } else {
          regStates[id] = RegState.failed;
          regReasons[id] =
              'No password saved on this device — edit the account and enter its password.';
        }
      }
      notifyListeners();
      return null;
    } catch (e) {
      return 'Could not read this backup: $e';
    }
  }
}
