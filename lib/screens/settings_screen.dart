import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../models.dart';
import '../services/app_state.dart';
import '../widgets/ui.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings',
            style: TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          _section('Accounts'),
          if (state.accounts.isEmpty)
            const Card(
              child: ListTile(
                title: Text('No SIP accounts yet'),
                subtitle: Text(
                    'Add your PBX / VoIP account to start calling. Any provider with SIP over WebSocket (WSS) works.'),
              ),
            ),
          ...state.accounts.map((a) {
            final reg = state.regStates[a.id] ?? RegState.unknown;
            final reason = state.regReasons[a.id] ?? '';
            return Card(
              child: ListTile(
                leading: StatusDot(color: _regColor(reg), size: 12),
                title: Text(a.displayName,
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(
                    '${a.username}@${a.domain}\n${reg.label}${reason.isNotEmpty ? ' — $reason' : ''}'),
                isThreeLine: true,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (reg != RegState.registered)
                      IconButton(
                        tooltip: 'Register now',
                        icon: const Icon(Icons.refresh),
                        onPressed: () => state.reregisterAccount(a.id),
                      ),
                    IconButton(
                      tooltip: 'Share via QR',
                      icon: const Icon(Icons.qr_code_rounded),
                      onPressed: () => _showQr(context, state, a),
                    ),
                    IconButton(
                      tooltip: 'Delete',
                      icon: const Icon(Icons.delete_outline,
                          color: XColors.danger),
                      onPressed: () async {
                        final ok = await showDialog<bool>(
                          context: context,
                          builder: (context) => AlertDialog(
                            title: const Text('Delete account?'),
                            content: Text(
                                'Delete ${a.displayName} (${a.username}@${a.domain})?'),
                            actions: [
                              TextButton(
                                  onPressed: () =>
                                      Navigator.pop(context, false),
                                  child: const Text('Cancel')),
                              FilledButton(
                                  onPressed: () =>
                                      Navigator.pop(context, true),
                                  child: const Text('Delete')),
                            ],
                          ),
                        );
                        if (ok == true) state.deleteAccount(a.id);
                      },
                    ),
                  ],
                ),
                onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                        builder: (_) => AccountEditorScreen(account: a))),
              ),
            );
          }),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                    builder: (_) => const AccountEditorScreen())),
            icon: const Icon(Icons.add),
            label: const Text('Add SIP account'),
          ),
          const SizedBox(height: 8),
          const Text(
            'SIP over WebSocket (WSS) only — Asterisk, FreePBX, FreeSWITCH, 3CX, Kamailio. Raw UDP SIP is not supported by the sip_ua stack. If your server has no WSS endpoint, ask your provider to enable it (Asterisk: http.conf + pjsip transport wss).',
            style: TextStyle(fontSize: 12),
          ),
          _section('Calls'),
          SwitchListTile(
            title: const Text('Do Not Disturb'),
            subtitle: const Text('Decline incoming calls automatically'),
            value: state.dnd,
            onChanged: (v) {
              state.dnd = v;
              state.saveSettings();
            },
          ),
          SwitchListTile(
            title: const Text('Auto-answer'),
            subtitle: const Text('Answer incoming calls automatically'),
            value: state.autoAnswer,
            onChanged: (v) {
              state.autoAnswer = v;
              state.saveSettings();
            },
          ),
          if (state.autoAnswer)
            ListTile(
              title: const Text('Auto-answer delay'),
              trailing: DropdownButton<int>(
                value: state.autoAnswerDelay,
                items: [0, 2, 5, 10, 15]
                    .map((s) => DropdownMenuItem(
                        value: s, child: Text('$s sec')))
                    .toList(),
                onChanged: (v) {
                  if (v == null) return;
                  state.autoAnswerDelay = v;
                  state.saveSettings();
                },
              ),
            ),
          ListTile(
            title: const Text('Call forwarding'),
            subtitle: const Text(
                'Numbers are stored per account. Forwarding itself is applied on your PBX/server — XCALL cannot force it from the client.'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _showForwarding(context, state),
          ),
          _section('Audio & codecs'),
          SwitchListTile(
            title: const Text('Speaker by default'),
            value: state.speakerDefault,
            onChanged: (v) {
              state.speakerDefault = v;
              state.saveSettings();
            },
          ),
          SwitchListTile(
            title: const Text('Echo cancellation'),
            value: state.echoCancellation,
            onChanged: (v) {
              state.echoCancellation = v;
              state.saveSettings();
            },
          ),
          SwitchListTile(
            title: const Text('Noise suppression'),
            value: state.noiseSuppression,
            onChanged: (v) {
              state.noiseSuppression = v;
              state.saveSettings();
            },
          ),
          ListTile(
            title: const Text('Preferred codec'),
            subtitle: const Text(
                'WebRTC negotiates from Opus, G.722, PCMU, PCMA, iLBC. Your preference is requested first where the stack allows.'),
            trailing: DropdownButton<String>(
              value: state.preferredCodec,
              items: ['Opus', 'G.722', 'PCMU', 'PCMA', 'iLBC']
                  .map((c) =>
                      DropdownMenuItem(value: c, child: Text(c)))
                  .toList(),
              onChanged: (v) {
                if (v == null) return;
                state.preferredCodec = v;
                state.saveSettings();
              },
            ),
          ),
          ListTile(
            title: const Text('STUN / TURN server'),
            subtitle: Text(
                'STUN: ${state.stunServer}${state.turnServer.isNotEmpty ? '\nTURN: ${state.turnServer}' : ''}'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _showStunEditor(context, state),
          ),
          ListTile(
            title: const Text('Microphone / speaker (Windows)'),
            subtitle: const Text('Pick input & output devices'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () async {
              await state.refreshAudioDevices();
              if (context.mounted) _showAudioDevices(context, state);
            },
          ),
          _section('Push & notifications'),
          SwitchListTile(
            title: const Text('Push incoming calls'),
            subtitle: const Text('FCM push for incoming calls (mobile)'),
            value: state.pushEnabled,
            onChanged: (v) {
              state.pushEnabled = v;
              state.saveSettings();
            },
          ),
          ListTile(
            title: const Text('Push status'),
            subtitle: Text(state.push.statusDetail),
            leading: Icon(
              Icons.circle,
              color: switch (state.push.status) {
                _ => state.push.status.name == 'configured'
                    ? XColors.emerald
                    : state.push.status.name == 'unsupported'
                        ? Colors.grey
                        : XColors.amber,
              },
              size: 14,
            ),
          ),
          if (state.push.fcmToken != null)
            ListTile(
              title: const Text('FCM token'),
              subtitle: Text(
                  '${state.push.fcmToken!.substring(0, 24)}… (tap to copy full token)',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis),
              trailing: const Icon(Icons.copy),
              onTap: () {
                Clipboard.setData(
                    ClipboardData(text: state.push.fcmToken!));
                ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('FCM token copied')));
              },
            ),
          OutlinedButton.icon(
            onPressed: () {
              state.demoPushCall();
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                  content: Text(
                      'Simulated push incoming call — the same CallKit path a real FCM push takes.')));
            },
            icon: const Icon(Icons.notifications_active),
            label: const Text('Test push (simulate FCM incoming call)'),
          ),
          const SizedBox(height: 6),
          const Text(
            'Killed-app push needs a Firebase project (google-services.json) AND a server-side push gateway that watches SIP INVITEs and sends FCM. Neither is bundled in v1 — see README.',
            style: TextStyle(fontSize: 12),
          ),
          _section('Appearance'),
          SwitchListTile(
            title: const Text('Dark theme'),
            value: state.darkMode,
            onChanged: (v) {
              state.darkMode = v;
              state.saveSettings();
            },
          ),
          SwitchListTile(
            title: const Text('Ringtone'),
            value: state.ringtoneEnabled,
            onChanged: (v) {
              state.ringtoneEnabled = v;
              state.saveSettings();
            },
          ),
          SwitchListTile(
            title: const Text('Vibration'),
            value: state.vibrationEnabled,
            onChanged: (v) {
              state.vibrationEnabled = v;
              state.saveSettings();
            },
          ),
          _section('Demo mode'),
          SwitchListTile(
            title: const Text('Demo mode'),
            subtitle: const Text(
                'No SIP server needed — simulates calls, SMS and push so you can see every screen.'),
            value: state.demoMode,
            onChanged: (v) => state.setDemoMode(v),
          ),
          if (state.demoMode)
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton(
                    onPressed: state.demoIncomingCall,
                    child: const Text('Simulate incoming call')),
                OutlinedButton(
                    onPressed: state.demoIncomingSms,
                    child: const Text('Simulate incoming SMS')),
                OutlinedButton(
                    onPressed: state.demoPushCall,
                    child: const Text('Simulate push call')),
              ],
            ),
          _section('Recordings'),
          const Text(
            'In-call recording records your microphone only in v1 — the other side is captured only if on speaker. Full two-way call recording needs a native module (v2). Always tell the other party you are recording.',
            style: TextStyle(fontSize: 12),
          ),
          const SizedBox(height: 6),
          if (state.recordings.isEmpty)
            const Text('No recordings yet.',
                style: TextStyle(fontSize: 13)),
          ...state.recordings.map((r) => ListTile(
                leading: const Icon(Icons.mic),
                title: Text(r.peer),
                subtitle: Text('${fmtTimeAgo(r.time)}\n${r.path}',
                    maxLines: 2),
                isThreeLine: true,
              )),
          _section('Backup & restore'),
          const Text(
            'Backup includes accounts (WITHOUT passwords), settings, contacts and the block list. After restore, re-enter each account password.',
            style: TextStyle(fontSize: 12),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _showBackup(context, state),
                  icon: const Icon(Icons.backup_outlined),
                  label: const Text('Export backup (JSON)'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _showImport(context, state),
                  icon: const Icon(Icons.restore),
                  label: const Text('Import backup'),
                ),
              ),
            ],
          ),
          _section('About'),
          const ListTile(
            leading: XLogo(size: 44),
            title: Text('XCALL',
                style: TextStyle(fontWeight: FontWeight.w900)),
            subtitle: Text('Version 1.0.0+1\nSIP softphone for Android & Windows'),
            isThreeLine: true,
          ),
          const ListTile(
            title: Text('Developer'),
            subtitle: Text('Nohin Tafsir Rafi / @rafixb'),
          ),
          const ListTile(
            title: Text('Built with'),
            subtitle: Text(
                'Flutter · sip_ua (SIP over WebSocket) · flutter_webrtc · flutter_callkit_incoming (mobile) · Firebase Cloud Messaging (client side)'),
          ),
        ],
      ),
    );
  }

  Widget _section(String title) {
    return Padding(
      padding: const EdgeInsets.only(top: 22, bottom: 6),
      child: Text(title,
          style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.0,
              color: XColors.emerald)),
    );
  }

  Color _regColor(RegState s) => switch (s) {
        RegState.registered => XColors.emerald,
        RegState.registering => XColors.amber,
        RegState.failed => XColors.danger,
        RegState.standby => Colors.grey,
        _ => Colors.grey,
      };

  void _showQr(BuildContext context, AppState state, SipAccount a) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Share ${a.displayName}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            QrImageView(
              data: state.accountQrJson(a),
              version: QrVersions.auto,
              size: 220,
              backgroundColor: Colors.white,
            ),
            const SizedBox(height: 10),
            const Text(
              'Scan to import the account on another XCALL install. The QR contains server + username only — NEVER the password. The password must be typed on the other device.',
              style: TextStyle(fontSize: 12),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close')),
        ],
      ),
    );
  }

  void _showForwarding(BuildContext context, AppState state) {
    final account = state.activeAccount;
    if (account == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Add a SIP account first.')));
      return;
    }
    final uncond = TextEditingController(text: account.callForwardUnconditional);
    final busy = TextEditingController(text: account.callForwardBusy);
    final noAnswer =
        TextEditingController(text: account.callForwardNoAnswer);
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Call forwarding — ${account.displayName}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
                controller: uncond,
                decoration: const InputDecoration(
                    labelText: 'Unconditional (always)')),
            TextField(
                controller: busy,
                decoration:
                    const InputDecoration(labelText: 'When busy')),
            TextField(
                controller: noAnswer,
                decoration: const InputDecoration(
                    labelText: 'When no answer')),
            const SizedBox(height: 10),
            const Text(
              'XCALL stores these numbers. Forwarding is enforced by your PBX — enable the matching feature codes / portal setting there.',
              style: TextStyle(fontSize: 12),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              account.callForwardUnconditional = uncond.text.trim();
              account.callForwardBusy = busy.text.trim();
              account.callForwardNoAnswer = noAnswer.text.trim();
              await state.addOrUpdateAccountKeepPassword(account);
              if (context.mounted) Navigator.pop(context);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  void _showStunEditor(BuildContext context, AppState state) {
    final stun = TextEditingController(text: state.stunServer);
    final turn = TextEditingController(text: state.turnServer);
    final turnUser = TextEditingController(text: state.turnUsername);
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('STUN / TURN'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
                controller: stun,
                decoration:
                    const InputDecoration(labelText: 'STUN server')),
            TextField(
                controller: turn,
                decoration:
                    const InputDecoration(labelText: 'TURN server (optional)')),
            TextField(
                controller: turnUser,
                decoration: const InputDecoration(
                    labelText: 'TURN username (optional)')),
            const SizedBox(height: 8),
            const Text(
              'TURN password is not stored in v1 — use a TURN server without auth, or ask for TURN credential support in v2.',
              style: TextStyle(fontSize: 12),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              state.stunServer = stun.text.trim();
              state.turnServer = turn.text.trim();
              state.turnUsername = turnUser.text.trim();
              state.saveSettings();
              Navigator.pop(context);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  void _showAudioDevices(BuildContext context, AppState state) {
    final devices = state.audioDevices;
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Audio devices'),
        content: SizedBox(
          width: double.maxFinite,
          child: devices.isEmpty
              ? const Text('No audio devices found.')
              : ListView(
                  shrinkWrap: true,
                  children: devices
                      .map((d) => ListTile(
                            leading: Icon(d.kind == 'audioinput'
                                ? Icons.mic
                                : Icons.volume_up),
                            title: Text(d.label.isEmpty
                                ? '(unnamed device)'
                                : d.label),
                            subtitle: Text(d.kind ?? ''),
                          ))
                      .toList(),
                ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close')),
        ],
      ),
    );
  }

  void _showBackup(BuildContext context, AppState state) {
    final json = state.exportBackupJson();
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Backup (JSON)'),
        content: SingleChildScrollView(child: SelectableText(json)),
        actions: [
          TextButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: json));
              Navigator.pop(context);
              ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Backup JSON copied')));
            },
            child: const Text('Copy'),
          ),
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close')),
        ],
      ),
    );
  }

  void _showImport(BuildContext context, AppState state) {
    final controller = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Import backup'),
        content: TextField(
          controller: controller,
          maxLines: 8,
          decoration: const InputDecoration(
            hintText: 'Paste backup JSON here…',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              final err =
                  await state.importBackupJson(controller.text);
              if (context.mounted) {
                Navigator.pop(context);
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                    content: Text(err ??
                        'Backup imported. Re-enter account passwords.')));
              }
            },
            child: const Text('Import'),
          ),
        ],
      ),
    );
  }
}

class AccountEditorScreen extends StatefulWidget {
  const AccountEditorScreen({super.key, this.account});
  final SipAccount? account;

  @override
  State<AccountEditorScreen> createState() => _AccountEditorScreenState();
}

class _AccountEditorScreenState extends State<AccountEditorScreen> {
  late final SipAccount _account;
  late final TextEditingController _password;
  late final TextEditingController _displayName;
  late final TextEditingController _username;
  late final TextEditingController _domain;
  late final TextEditingController _port;
  late final TextEditingController _wsUrl;
  late final TextEditingController _stun;
  late final TextEditingController _voicemail;
  bool _showPassword = false;

  @override
  void initState() {
    super.initState();
    _account = widget.account?.copy() ??
        SipAccount(displayName: '', username: '', domain: '');
    _password = TextEditingController();
    _displayName = TextEditingController(text: _account.displayName);
    _username = TextEditingController(text: _account.username);
    _domain = TextEditingController(text: _account.domain);
    _port = TextEditingController(text: _account.port.toString());
    _wsUrl = TextEditingController(text: _account.wsUrl);
    _stun = TextEditingController(text: _account.stunServer);
    _voicemail = TextEditingController(text: _account.voicemailNumber);
  }

  @override
  void dispose() {
    _password.dispose();
    _displayName.dispose();
    _username.dispose();
    _domain.dispose();
    _port.dispose();
    _wsUrl.dispose();
    _stun.dispose();
    _voicemail.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isNew = widget.account == null;
    return Scaffold(
      appBar: AppBar(
          title: Text(isNew ? 'Add SIP account' : 'Edit account',
              style: const TextStyle(fontWeight: FontWeight.w800))),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          TextField(
            decoration: const InputDecoration(
                labelText: 'Display name', border: OutlineInputBorder()),
            controller: _displayName,
            onChanged: (v) => _account.displayName = v,
          ),
          const SizedBox(height: 12),
          TextField(
            decoration: const InputDecoration(
                labelText: 'SIP user / extension *',
                hintText: '1001',
                border: OutlineInputBorder()),
            controller: _username,
            onChanged: (v) => _account.username = v,
          ),
          const SizedBox(height: 12),
          TextField(
            decoration: const InputDecoration(
                labelText: 'Password *',
                hintText: 'Stored securely, never in backups',
                border: OutlineInputBorder()),
            controller: _password,
            obscureText: !_showPassword,
            onChanged: (_) {},
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: () => setState(() => _showPassword = !_showPassword),
              icon: Icon(
                  _showPassword ? Icons.visibility_off : Icons.visibility),
              label: Text(_showPassword ? 'Hide' : 'Show'),
            ),
          ),
          TextField(
            decoration: const InputDecoration(
                labelText: 'Domain / host *',
                hintText: 'pbx.example.com',
                border: OutlineInputBorder()),
            controller: _domain,
            onChanged: (v) => _account.domain = v,
          ),
          const SizedBox(height: 12),
          TextField(
            decoration: const InputDecoration(
                labelText: 'Port', border: OutlineInputBorder()),
            keyboardType: TextInputType.number,
            controller: _port,
            onChanged: (v) =>
                _account.port = int.tryParse(v) ?? _account.port,
          ),
          const SizedBox(height: 12),
          TextField(
            decoration: const InputDecoration(
                labelText: 'WebSocket URL (optional)',
                hintText: 'wss://pbx.example.com:8089/ws',
                helperText:
                    'Leave blank to auto-derive wss://<domain>:8089/ws',
                border: OutlineInputBorder()),
            controller: _wsUrl,
            onChanged: (v) => _account.wsUrl = v,
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _account.transport,
            decoration: const InputDecoration(
                labelText: 'Transport', border: OutlineInputBorder()),
            items: const [
              DropdownMenuItem(value: 'WSS', child: Text('WSS (WebSocket Secure)')),
              DropdownMenuItem(value: 'TCP', child: Text('TCP (raw SIP over TCP)')),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _account.transport = v);
            },
          ),
          const SizedBox(height: 12),
          TextField(
            decoration: const InputDecoration(
                labelText: 'STUN server', border: OutlineInputBorder()),
            controller: _stun,
            onChanged: (v) => _account.stunServer = v,
          ),
          const SizedBox(height: 12),
          TextField(
            decoration: const InputDecoration(
                labelText: 'Voicemail number (optional)',
                hintText: '*97 or 1234',
                border: OutlineInputBorder()),
            controller: _voicemail,
            onChanged: (v) => _account.voicemailNumber = v,
          ),
          const SizedBox(height: 12),
          SwitchListTile(
            title: const Text('Register on startup'),
            value: _account.registerOnStartup,
            onChanged: (v) => setState(() => _account.registerOnStartup = v),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () async {
              if (_account.username.trim().isEmpty ||
                  _account.domain.trim().isEmpty) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                    content:
                        Text('SIP user and domain are required.')));
                return;
              }
              if (isNew && _password.text.isEmpty) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                    content: Text('Password is required for a new account.')));
                return;
              }
              if (_account.displayName.trim().isEmpty) {
                _account.displayName = _account.username;
              }
              // When editing and the password field is empty, keep the
              // stored password instead of clearing it.
              final state = context.read<AppState>();
              if (!isNew && _password.text.isEmpty) {
                await state.addOrUpdateAccountKeepPassword(_account);
              } else {
                await state.addOrUpdateAccount(_account, _password.text);
              }
              if (context.mounted) Navigator.pop(context);
            },
            child: Text(isNew ? 'Save & register' : 'Save'),
          ),
          if (!isNew) ...[
            const SizedBox(height: 10),
            OutlinedButton(
              onPressed: () async {
                final json = jsonEncode(_account.toJson());
                await Clipboard.setData(ClipboardData(text: json));
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                      content: Text(
                          'Account JSON copied (no password included).')));
                }
              },
              child: const Text('Copy account JSON (no password)'),
            ),
          ],
        ],
      ),
    );
  }
}
