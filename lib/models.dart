import 'package:uuid/uuid.dart';

const _uuid = Uuid();

/// One SIP account. The password is NEVER stored in this object or in
/// SharedPreferences — it lives in flutter_secure_storage under `xcall_pw_<id>`.
class SipAccount {
  SipAccount({
    String? id,
    required this.displayName,
    required this.username,
    required this.domain,
    this.port = 5060,
    this.serverHost = '',
    this.wsUrl = '',
    this.transport = 'WSS',
    this.stunServer = 'stun:stun.l.google.com:19302',
    this.turnServer = '',
    this.turnUsername = '',
    this.registerOnStartup = true,
    this.outboundProxy = '',
    this.ringtone = 'Default',
    this.callForwardUnconditional = '',
    this.callForwardBusy = '',
    this.callForwardNoAnswer = '',
    this.voicemailNumber = '',
  }) : id = id ?? _uuid.v4();

  final String id;
  String displayName;
  String username; // extension / SIP user
  String domain; // SIP domain / host
  int port;
  String serverHost; // SIP server host when it differs from the domain
  String wsUrl; // wss://host:port/ws — auto-derived from domain when blank
  String transport; // 'WSS' | 'UDP' | 'TCP' | 'TLS'
  String stunServer;
  String turnServer;
  String turnUsername;
  bool registerOnStartup;
  String outboundProxy;
  String ringtone;
  String callForwardUnconditional;
  String callForwardBusy;
  String callForwardNoAnswer;
  String voicemailNumber;

  String get sipUri => 'sip:$username@$domain';

  /// The host the SIP engine actually connects to (explicit server host,
  /// else the domain).
  String get effectiveHost =>
      serverHost.trim().isNotEmpty ? serverHost.trim() : domain.trim();

  /// True when this account needs the native Linphone engine (raw SIP over
  /// UDP or TLS). WSS/TCP stay on the sip_ua (WebSocket) engine.
  bool get usesNativeEngine => transport == 'UDP' || transport == 'TLS';

  /// Human-readable endpoint the app will attempt, shown in Diagnostics so
  /// a stuck registration can never hide what it tried.
  String get attemptedEndpoint => switch (transport) {
        'WSS' => effectiveWsUrl,
        'UDP' => 'sip:$effectiveHost:$port (UDP)',
        'TLS' => 'sip:$effectiveHost:$port (TLS)',
        _ => 'sip:$effectiveHost:$port (TCP)',
      };

  /// Default transport for a domain. amarip.net is a Semux VoIP gateway
  /// panel: it exposes UDP SIP on 5060 and (as far as anyone has shown) no
  /// WebSocket endpoint — defaulting it to WSS is what left Rafi's account
  /// stuck on "Registering…" forever in v1.
  static String defaultTransportFor(String domain) =>
      domain.trim().toLowerCase() == 'amarip.net' ? 'UDP' : 'WSS';

  static int defaultPortFor(String transport) => switch (transport) {
        'TLS' => 5061,
        'WSS' => 8089,
        _ => 5060,
      };

  String get effectiveWsUrl {
    if (wsUrl.trim().isNotEmpty) return wsUrl.trim();
    return 'wss://$domain:8089/ws';
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'displayName': displayName,
        'username': username,
        'domain': domain,
        'port': port,
        'serverHost': serverHost,
        'wsUrl': wsUrl,
        'transport': transport,
        'stunServer': stunServer,
        'turnServer': turnServer,
        'turnUsername': turnUsername,
        'registerOnStartup': registerOnStartup,
        'outboundProxy': outboundProxy,
        'ringtone': ringtone,
        'callForwardUnconditional': callForwardUnconditional,
        'callForwardBusy': callForwardBusy,
        'callForwardNoAnswer': callForwardNoAnswer,
        'voicemailNumber': voicemailNumber,
      };

  factory SipAccount.fromJson(Map<String, dynamic> j) => SipAccount(
        id: j['id'] as String?,
        displayName: (j['displayName'] ?? '') as String,
        username: (j['username'] ?? '') as String,
        domain: (j['domain'] ?? '') as String,
        port: (j['port'] ?? 5060) as int,
        serverHost: (j['serverHost'] ?? '') as String,
        wsUrl: (j['wsUrl'] ?? '') as String,
        transport: (j['transport'] ?? 'WSS') as String,
        stunServer: (j['stunServer'] ?? 'stun:stun.l.google.com:19302') as String,
        turnServer: (j['turnServer'] ?? '') as String,
        turnUsername: (j['turnUsername'] ?? '') as String,
        registerOnStartup: (j['registerOnStartup'] ?? true) as bool,
        outboundProxy: (j['outboundProxy'] ?? '') as String,
        ringtone: (j['ringtone'] ?? 'Default') as String,
        callForwardUnconditional: (j['callForwardUnconditional'] ?? '') as String,
        callForwardBusy: (j['callForwardBusy'] ?? '') as String,
        callForwardNoAnswer: (j['callForwardNoAnswer'] ?? '') as String,
        voicemailNumber: (j['voicemailNumber'] ?? '') as String,
      );

  SipAccount copy() => SipAccount.fromJson(toJson());
}

enum RegState { unknown, registering, registered, failed, unregistered, standby }

/// Per-account connection diagnostics — the answer to "why is it stuck on
/// Registering?". Updated on every registration attempt, transport event
/// and failure. Shown on the account card + the Diagnostics sheet.
class AccountDiagnostics {
  AccountDiagnostics({required this.endpoint});
  String endpoint; // what the app actually tried (URL or host:port)
  String transportState = ''; // last transportStateChanged, if any
  String lastCause = ''; // last SIP cause / native reason
  DateTime? lastAttemptAt;
  final List<String> log = []; // last 50 lines, newest last

  void addLine(String line) {
    final ts = DateTime.now();
    final hh = ts.hour.toString().padLeft(2, '0');
    final mm = ts.minute.toString().padLeft(2, '0');
    final ss = ts.second.toString().padLeft(2, '0');
    log.add('$hh:$mm:$ss $line');
    if (log.length > 50) log.removeRange(0, log.length - 50);
  }
}

extension RegStateLabel on RegState {
  String get label => switch (this) {
        RegState.unknown => 'Unknown',
        RegState.registering => 'Registering…',
        RegState.registered => 'Registered',
        RegState.failed => 'Failed',
        RegState.unregistered => 'Unregistered',
        RegState.standby => 'Standby',
      };
}

enum CallDirection { incoming, outgoing, missed }

class CallRecord {
  CallRecord({
    String? id,
    required this.number,
    this.name,
    required this.direction,
    required this.time,
    this.durationSeconds = 0,
    this.accountId,
    this.note,
  }) : id = id ?? _uuid.v4();

  final String id;
  final String number;
  final String? name;
  final CallDirection direction;
  final DateTime time;
  final int durationSeconds;
  final String? accountId;
  final String? note;

  Map<String, dynamic> toJson() => {
        'id': id,
        'number': number,
        'name': name,
        'direction': direction.name,
        'time': time.toIso8601String(),
        'durationSeconds': durationSeconds,
        'accountId': accountId,
        'note': note,
      };

  factory CallRecord.fromJson(Map<String, dynamic> j) => CallRecord(
        id: j['id'] as String?,
        number: (j['number'] ?? '') as String,
        name: j['name'] as String?,
        direction: CallDirection.values.firstWhere(
          (d) => d.name == (j['direction'] ?? 'missed'),
          orElse: () => CallDirection.missed,
        ),
        time: DateTime.tryParse((j['time'] ?? '') as String) ?? DateTime.now(),
        durationSeconds: (j['durationSeconds'] ?? 0) as int,
        accountId: j['accountId'] as String?,
        note: j['note'] as String?,
      );
}

/// One SIP MESSAGE thread (per remote number / SIP URI).
class ChatThread {
  ChatThread({
    String? id,
    required this.peer,
    this.peerName,
    List<ChatMsg>? messages,
    this.unread = 0,
  })  : id = id ?? _uuid.v4(),
        messages = messages ?? [];

  final String id;
  final String peer;
  String? peerName;
  List<ChatMsg> messages;
  int unread;

  Map<String, dynamic> toJson() => {
        'id': id,
        'peer': peer,
        'peerName': peerName,
        'unread': unread,
        'messages': messages.map((m) => m.toJson()).toList(),
      };

  factory ChatThread.fromJson(Map<String, dynamic> j) => ChatThread(
        id: j['id'] as String?,
        peer: (j['peer'] ?? '') as String,
        peerName: j['peerName'] as String?,
        unread: (j['unread'] ?? 0) as int,
        messages: ((j['messages'] ?? []) as List)
            .map((m) => ChatMsg.fromJson(Map<String, dynamic>.from(m as Map)))
            .toList(),
      );
}

enum MsgStatus { sending, sent, delivered, failed }

class ChatMsg {
  ChatMsg({
    String? id,
    required this.body,
    required this.outgoing,
    required this.time,
    this.status = MsgStatus.sent,
  }) : id = id ?? _uuid.v4();

  final String id;
  final String body;
  final bool outgoing;
  final DateTime time;
  MsgStatus status;

  Map<String, dynamic> toJson() => {
        'id': id,
        'body': body,
        'outgoing': outgoing,
        'time': time.toIso8601String(),
        'status': status.name,
      };

  factory ChatMsg.fromJson(Map<String, dynamic> j) => ChatMsg(
        id: j['id'] as String?,
        body: (j['body'] ?? '') as String,
        outgoing: (j['outgoing'] ?? false) as bool,
        time: DateTime.tryParse((j['time'] ?? '') as String) ?? DateTime.now(),
        status: MsgStatus.values.firstWhere(
          (s) => s.name == (j['status'] ?? 'sent'),
          orElse: () => MsgStatus.sent,
        ),
      );
}

class AppNotification {
  AppNotification({
    String? id,
    required this.title,
    required this.body,
    required this.time,
    this.kind = 'info',
    this.read = false,
  }) : id = id ?? _uuid.v4();

  final String id;
  final String title;
  final String body;
  final DateTime time;
  final String kind; // info | missed | voicemail | message | push
  bool read;

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'body': body,
        'time': time.toIso8601String(),
        'kind': kind,
        'read': read,
      };

  factory AppNotification.fromJson(Map<String, dynamic> j) => AppNotification(
        id: j['id'] as String?,
        title: (j['title'] ?? '') as String,
        body: (j['body'] ?? '') as String,
        time: DateTime.tryParse((j['time'] ?? '') as String) ?? DateTime.now(),
        kind: (j['kind'] ?? 'info') as String,
        read: (j['read'] ?? false) as bool,
      );
}

class RecordingEntry {
  RecordingEntry({required this.path, required this.time, required this.peer});
  final String path;
  final DateTime time;
  final String peer;

  Map<String, dynamic> toJson() => {
        'path': path,
        'time': time.toIso8601String(),
        'peer': peer,
      };

  factory RecordingEntry.fromJson(Map<String, dynamic> j) => RecordingEntry(
        path: (j['path'] ?? '') as String,
        time: DateTime.tryParse((j['time'] ?? '') as String) ?? DateTime.now(),
        peer: (j['peer'] ?? '') as String,
      );
}

/// Simple in-app contact (used on Windows + as fallback when the
/// phone-contacts permission is denied). Phone contacts are merged in at runtime.
class LocalContact {
  LocalContact({
    String? id,
    required this.name,
    required this.number,
    this.favorite = false,
    this.presence = 'Unknown',
    this.ringtone,
  }) : id = id ?? _uuid.v4();

  final String id;
  String name;
  String number;
  bool favorite;
  String presence; // Online | Offline | Busy | Unknown (server BLF not in v1)
  String? ringtone;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'number': number,
        'favorite': favorite,
        'presence': presence,
        'ringtone': ringtone,
      };

  factory LocalContact.fromJson(Map<String, dynamic> j) => LocalContact(
        id: j['id'] as String?,
        name: (j['name'] ?? '') as String,
        number: (j['number'] ?? '') as String,
        favorite: (j['favorite'] ?? false) as bool,
        presence: (j['presence'] ?? 'Unknown') as String,
        ringtone: j['ringtone'] as String?,
      );
}
