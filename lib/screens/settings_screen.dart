import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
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
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
        children: [
          const XSectionLabel('Accounts'),
          if (state.accounts.isEmpty)
            const XCard(
              child: ListTile(
                title: Text('No SIP accounts yet'),
                subtitle: Text(
                    'Add your PBX / VoIP account to start calling. WSS works everywhere; UDP / TLS use the native Linphone engine on Android and Windows.'),
              ),
            ),
          ...state.accounts.map((a) {
            final reg = state.regStates[a.id] ?? RegState.unknown;
            final reason = state.regReasons[a.id] ?? '';
            final diag = state.diagnostics[a.id];
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: XCard(
                onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                        builder: (_) => AccountEditorScreen(account: a))),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        XAvatar(name: a.displayName, size: 46),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(a.displayName,
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleMedium),
                              const SizedBox(height: 2),
                              Text(
                                '${a.username}@${a.domain}',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${a.transport} · ${a.attemptedEndpoint}',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: Theme.of(context)
                                      .textTheme
                                      .bodySmall
                                      ?.color,
                                  fontFamily: 'monospace',
                                ),
                              ),
                            ],
                          ),
                        ),
                        XStatusPill(state: reg),
                      ],
                    ),
                    if (reason.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text(
                        reason,
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.4,
                          color: reg == RegState.failed
                              ? XColors.danger
                              : Theme.of(context).textTheme.bodySmall?.color,
                        ),
                      ),
                    ],
                    if (diag != null && diag.lastAttemptAt != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        'Last attempt ${fmtTimeAgo(diag.lastAttemptAt!)}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        if (reg != RegState.registered)
                          _AccountAction(
                            icon: Icons.refresh_rounded,
                            label: reg == RegState.registering
                                ? 'Registering…'
                                : 'Retry',
                            // While a registration is in flight the button
                            // is disabled: a second tap used to start a
                            // parallel engine attempt.
                            onTap: reg == RegState.registering
                                ? null
                                : () => state.reregisterAccount(a.id),
                          ),
                        const SizedBox(width: 8),
                        _AccountAction(
                          icon: Icons.analytics_outlined,
                          label: 'Diagnostics',
                          onTap: () => _showDiagnostics(context, state, a),
                        ),
                        const Spacer(),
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
                  ],
                ),
              ),
            );
          }),
          const SizedBox(height: 4),
          FilledButton.icon(
            onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                    builder: (_) => const AccountEditorScreen())),
            icon: const Icon(Icons.add),
            label: const Text('Add SIP account'),
          ),
          const SizedBox(height: 10),
          Text(
            'Transports: WSS (WebSocket, everywhere) and TCP use the WebSocket engine. UDP and TLS use the native Linphone engine — Linphone SDK 5.5.x on Android, 5.3.19 on Windows. amarip.net defaults to UDP 5060 (Semux gateway, no WSS).',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const XSectionLabel('Calls'),
          XCard(
            padding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Column(
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Do Not Disturb'),
                  subtitle:
                      const Text('Decline incoming calls automatically'),
                  value: state.dnd,
                  onChanged: (v) {
                    state.dnd = v;
                    state.saveSettings();
                  },
                ),
                const Divider(height: 1),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Auto-answer'),
                  subtitle:
                      const Text('Answer incoming calls automatically'),
                  value: state.autoAnswer,
                  onChanged: (v) {
                    state.autoAnswer = v;
                    state.saveSettings();
                  },
                ),
                if (state.autoAnswer) ...[
                  const Divider(height: 1),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Auto-answer delay'),
                    trailing: DropdownButton<int>(
                      // Guard: an imported value outside the list used to
                      // crash Settings on open ("exactly one item").
                      value: [0, 2, 5, 10, 15].contains(state.autoAnswerDelay)
                          ? state.autoAnswerDelay
                          : 5,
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
                ],
                const Divider(height: 1),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Call forwarding'),
                  subtitle: const Text(
                      'Numbers are stored per account. Forwarding itself is applied on your PBX/server — XCALL cannot force it from the client.'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _showForwarding(context, state),
                ),
              ],
            ),
          ),
          const XSectionLabel('Audio & codecs'),
          XCard(
            padding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Column(
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Speaker by default'),
                  value: state.speakerDefault,
                  onChanged: (v) {
                    state.speakerDefault = v;
                    state.saveSettings();
                  },
                ),
                const Divider(height: 1),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Echo cancellation'),
                  value: state.echoCancellation,
                  onChanged: (v) {
                    state.echoCancellation = v;
                    state.saveSettings();
                  },
                ),
                const Divider(height: 1),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Noise suppression'),
                  value: state.noiseSuppression,
                  onChanged: (v) {
                    state.noiseSuppression = v;
                    state.saveSettings();
                  },
                ),
                const Divider(height: 1),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Preferred codec'),
                  subtitle: const Text(
                      'WebRTC negotiates from Opus, G.722, PCMU, PCMA, iLBC. Your preference is requested first where the stack allows.'),
                  trailing: DropdownButton<String>(
                    value: ['Opus', 'G.722', 'PCMU', 'PCMA', 'iLBC']
                            .contains(state.preferredCodec)
                        ? state.preferredCodec
                        : 'Opus',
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
                const Divider(height: 1),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('STUN / TURN server'),
                  subtitle: Text(
                      'STUN: ${state.stunServer}${state.turnServer.isNotEmpty ? '\nTURN: ${state.turnServer}' : ''}'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _showStunEditor(context, state),
                ),
                const Divider(height: 1),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Microphone / speaker (Windows)'),
                  subtitle: const Text('Pick input & output devices'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () async {
                    await state.refreshAudioDevices();
                    if (context.mounted) _showAudioDevices(context, state);
                  },
                ),
              ],
            ),
          ),
          const XSectionLabel('Push & notifications'),
          XCard(
            padding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Column(
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Push incoming calls'),
                  subtitle: const Text('FCM push for incoming calls (mobile)'),
                  value: state.pushEnabled,
                  onChanged: (v) {
                    state.pushEnabled = v;
                    state.saveSettings();
                  },
                ),
                const Divider(height: 1),
                ListTile(
                  contentPadding: EdgeInsets.zero,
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
                    contentPadding: EdgeInsets.zero,
                    title: const Text('FCM token'),
                    subtitle: Text(
                        '${state.push.fcmToken!.length > 24 ? '${state.push.fcmToken!.substring(0, 24)}…' : state.push.fcmToken!} (tap to copy full token)',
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
              ],
            ),
          ),
          const SizedBox(height: 12),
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
          const SizedBox(height: 8),
          Text(
            'Killed-app push needs a Firebase project (google-services.json) AND a server-side push gateway that watches SIP INVITEs and sends FCM. Neither is bundled in v1 — see README.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const XSectionLabel('Appearance'),
          XCard(
            padding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Column(
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Dark theme'),
                  value: state.darkMode,
                  onChanged: (v) {
                    state.darkMode = v;
                    state.saveSettings();
                  },
                ),
                const Divider(height: 1),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Ringtone'),
                  value: state.ringtoneEnabled,
                  onChanged: (v) {
                    state.ringtoneEnabled = v;
                    state.saveSettings();
                  },
                ),
                const Divider(height: 1),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Vibration'),
                  value: state.vibrationEnabled,
                  onChanged: (v) {
                    state.vibrationEnabled = v;
                    state.saveSettings();
                  },
                ),
              ],
            ),
          ),
          const XSectionLabel('Demo mode'),
          XCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Demo mode'),
                  subtitle: const Text(
                      'No SIP server needed — simulates calls, SMS and push so you can see every screen.'),
                  value: state.demoMode,
                  onChanged: (v) => state.setDemoMode(v),
                ),
                if (state.demoMode) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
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
                ],
              ],
            ),
          ),
          const XSectionLabel('Recordings'),
          Text(
            'In-call recording records your microphone only in v1 — the other side is captured only if on speaker. Full two-way call recording needs a native module (v2). Always tell the other party you are recording.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          if (state.recordings.isEmpty)
            const Text('No recordings yet.',
                style: TextStyle(fontSize: 13)),
          ...state.recordings.map((r) => XCard(
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.mic),
                  title: Text(r.peer),
                  subtitle: Text('${fmtTimeAgo(r.time)}\n${r.path}',
                      maxLines: 2),
                  isThreeLine: true,
                  // Tapping opens actions: copy the file path or delete
                  // the recording (with confirmation). The list used to
                  // do nothing at all on tap.
                  onTap: () => _showRecordingActions(context, state, r),
                ),
              )),
          const XSectionLabel('Backup & restore'),
          Text(
            'Backup includes accounts (WITHOUT passwords), settings, contacts and the block list. After restore, re-enter each account password.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 10),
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
          const XSectionLabel('About'),
          const XCard(
            child: Column(
              children: [
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: XLogo(size: 44),
                  title: Text('XCALL',
                      style: TextStyle(fontWeight: FontWeight.w800)),
                  subtitle: Text(
                      'Version 1.2.0+3\nSIP softphone for Android & Windows'),
                  isThreeLine: true,
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('Developer'),
                  subtitle: Text('Nohin Tafsir Rafi / @rafixb'),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('Built with'),
                  subtitle: Text(
                      'Flutter · sip_ua (SIP over WebSocket) · flutter_webrtc · Linphone (native UDP/TLS: flutter_phone_lib on Android, xcall_linphone plugin on Windows) · flutter_callkit_incoming (mobile) · Firebase Cloud Messaging (client side)'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Diagnostics bottom sheet: exactly what the app tried, what the
  /// transport said, the last SIP cause, and a Test connection button.
  /// This is the v1.1 answer to "why is it stuck on Registering?".
  void _showDiagnostics(
      BuildContext context, AppState state, SipAccount account) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      // ListenableBuilder (not StatefulBuilder): the sheet re-renders on
      // every AppState change, so the pill/reason/log stay live during a
      // 16 s Test connection instead of looking dead until it finishes —
      // and there is no setState-after-dispose when the sheet is dragged
      // away mid-test.
      builder: (context) => ListenableBuilder(
        listenable: state,
        builder: (context, _) {
          final diag = state.diagnostics[account.id];
          final reg = state.regStates[account.id] ?? RegState.unknown;
          final reason = state.regReasons[account.id] ?? '';
          return DraggableScrollableSheet(
            initialChildSize: 0.72,
            minChildSize: 0.5,
            maxChildSize: 0.92,
            expand: false,
            builder: (context, scroll) => ListView(
              controller: scroll,
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Theme.of(context).dividerColor,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: Text('Diagnostics — ${account.displayName}',
                          style: Theme.of(context).textTheme.titleLarge),
                    ),
                    XStatusPill(state: reg),
                  ],
                ),
                const SizedBox(height: 14),
                _diagRow('Account', '${account.username}@${account.domain}'),
                _diagRow('Transport', account.transport),
                _diagRow('Trying', account.attemptedEndpoint),
                if (diag != null) ...[
                  _diagRow('Transport state',
                      diag.transportState.isEmpty ? '—' : diag.transportState),
                  _diagRow('Last attempt',
                      diag.lastAttemptAt == null
                          ? '—'
                          : diag.lastAttemptAt.toString()),
                ],
                if (reason.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(reason,
                      style: TextStyle(
                          fontSize: 13,
                          height: 1.5,
                          color: reg == RegState.failed
                              ? XColors.danger
                              : Theme.of(context).textTheme.bodySmall?.color)),
                ],
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: reg == RegState.registering
                      ? null
                      : () async {
                          final result =
                              await state.testConnection(account.id);
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(result)));
                          }
                        },
                  icon: const Icon(Icons.wifi_find_rounded),
                  label: Text(reg == RegState.registering
                      ? 'Testing…'
                      : 'Test connection'),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: reg == RegState.registering
                      ? null
                      : () => state.reregisterAccount(account.id),
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Retry registration'),
                ),
                const SizedBox(height: 18),
                Text('LOG',
                    style: Theme.of(context).textTheme.labelSmall),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: XColors.darkBg,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    (diag == null || diag.log.isEmpty)
                        ? 'No attempts logged yet.'
                        : diag.log.reversed.join('\n'),
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11,
                      height: 1.6,
                      color: Color(0xFFB9C6D2),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _diagRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 118,
            child: Text(label,
                style: const TextStyle(
                    fontSize: 12.5, fontWeight: FontWeight.w700)),
          ),
          Expanded(
            child: Text(value,
                style: const TextStyle(fontSize: 12.5, height: 1.4)),
          ),
        ],
      ),
    );
  }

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
            child: const Text('Save')),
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
            child: const Text('Save')),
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
                      .map((d) {
                        final isMic = d.kind == 'audioinput';
                        final selected = isMic
                            ? state.selectedMicId == d.deviceId
                            : state.selectedSpeakerId == d.deviceId;
                        return ListTile(
                          leading: Icon(isMic
                              ? Icons.mic
                              : Icons.volume_up),
                          title: Text(d.label.isEmpty
                              ? '(unnamed device)'
                              : d.label),
                          subtitle: Text(
                              isMic ? 'Microphone' : 'Speaker / output'),
                          trailing: selected
                              ? const Icon(Icons.check,
                                  color: XColors.emerald)
                              : null,
                          onTap: () async {
                            // Actually select the device — previously the
                            // list had no onTap at all, so nothing was
                            // ever picked or saved.
                            try {
                              if (isMic) {
                                state.selectedMicId = d.deviceId;
                                await Helper.selectAudioInput(d.deviceId);
                              } else {
                                state.selectedSpeakerId = d.deviceId;
                                await Helper.selectAudioOutput(d.deviceId);
                              }
                            } catch (_) {}
                            await state.saveSettings();
                            if (context.mounted) {
                              Navigator.pop(context);
                              ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                      content: Text(
                                          '${isMic ? 'Microphone' : 'Speaker'} set to ${d.label.isEmpty ? '(unnamed device)' : d.label}')));
                            }
                          },
                        );
                      })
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

  void _showRecordingActions(
      BuildContext context, AppState state, RecordingEntry r) {
    showModalBottomSheet<void>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(r.peer),
              subtitle: Text(r.path, maxLines: 2),
            ),
            ListTile(
              leading: const Icon(Icons.copy),
              title: const Text('Copy file path'),
              onTap: () async {
                await Clipboard.setData(ClipboardData(text: r.path));
                if (context.mounted) {
                  Navigator.pop(context);
                  ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Path copied')));
                }
              },
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline, color: XColors.danger),
              title: const Text('Delete recording',
                  style: TextStyle(color: XColors.danger)),
              onTap: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (context) => AlertDialog(
                    title: const Text('Delete recording?'),
                    content: Text('Delete the recording with ${r.peer}?'),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(context, false),
                          child: const Text('Cancel')),
                      FilledButton(
                          onPressed: () => Navigator.pop(context, true),
                          child: const Text('Delete')),
                    ],
                  ),
                );
                if (ok == true) {
                  await state.deleteRecording(r.path);
                  if (context.mounted) Navigator.pop(context);
                }
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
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
            child: const Text('Copy')),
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
                        'Backup imported. Accounts with a saved password on this device are registering; re-enter passwords where asked.')));
              }
            },
            child: const Text('Import')),
        ],
      ),
    );
  }
}

/// Small pill action inside an account card (Retry / Diagnostics).
class _AccountAction extends StatelessWidget {
  const _AccountAction(
      {required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: XColors.emerald.withValues(alpha: enabled ? 0.12 : 0.05),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: XColors.emerald.withValues(alpha: enabled ? 0.35 : 0.15)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon,
                size: 15,
                color: XColors.emerald.withValues(alpha: enabled ? 1 : 0.45)),
            const SizedBox(width: 5),
            Text(label,
                style: TextStyle(
                    color: XColors.emerald.withValues(alpha: enabled ? 1 : 0.45),
                    fontWeight: FontWeight.w700,
                    fontSize: 12)),
          ],
        ),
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
  late final TextEditingController _serverHost;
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
    _serverHost = TextEditingController(text: _account.serverHost);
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
    _serverHost.dispose();
    _port.dispose();
    _wsUrl.dispose();
    _stun.dispose();
    _voicemail.dispose();
    super.dispose();
  }

  void _applyTransportDefault(String transport) {
    // Sensible ports per transport, so a new account is never left on a
    // stale port from another transport (e.g. TLS 5061 → UDP kept 5061
    // and registration failed against the wrong port).
    _account.port = SipAccount.defaultPortFor(transport);
    _port.text = _account.port.toString();
  }

  @override
  Widget build(BuildContext context) {
    final isNew = widget.account == null;
    final isWss = _account.transport == 'WSS';
    final isNative = _account.transport == 'UDP' || _account.transport == 'TLS';
    return Scaffold(
      appBar: AppBar(
          title: Text(isNew ? 'Add SIP account' : 'Edit account')),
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
            onChanged: (v) {
              _account.domain = v;
              // Known provider quirk: amarip.net is a Semux gateway with
              // UDP SIP on 5060 and no WSS — never default it to WSS.
              if (v.trim().toLowerCase() == 'amarip.net' &&
                  _account.transport == 'WSS') {
                setState(() {
                  _account.transport = 'UDP';
                  _account.port = 5060;
                  _port.text = '5060';
                });
              }
            },
          ),
          const SizedBox(height: 12),
          TextField(
            decoration: const InputDecoration(
                labelText: 'SIP server host (optional)',
                hintText: 'Leave blank to use the domain',
                border: OutlineInputBorder()),
            controller: _serverHost,
            onChanged: (v) => _account.serverHost = v,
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
          DropdownButtonFormField<String>(
            initialValue:
                SipAccount.isKnownTransport(_account.transport)
                    ? _account.transport
                    : 'WSS',
            decoration: const InputDecoration(
                labelText: 'Transport', border: OutlineInputBorder()),
            items: const [
              DropdownMenuItem(
                  value: 'WSS', child: Text('WSS — WebSocket Secure')),
              DropdownMenuItem(
                  value: 'UDP',
                  child: Text('UDP — raw SIP (native Linphone)')),
              DropdownMenuItem(
                  value: 'TCP', child: Text('TCP — raw SIP over TCP')),
              DropdownMenuItem(
                  value: 'TLS',
                  child: Text('TLS — encrypted SIP (native Linphone)')),
            ],
            onChanged: (v) {
              if (v == null) return;
              setState(() {
                _account.transport = v;
                _applyTransportDefault(v);
              });
            },
          ),
          const SizedBox(height: 8),
          Text(
            switch (_account.transport) {
              'UDP' =>
                'Native Linphone engine. Works with plain SIP gateways like amarip.net on port 5060.',
              'TLS' =>
                'Native Linphone engine. Encrypted SIP, usually port 5061.',
              'TCP' => 'SIP over TCP via the WebSocket engine.',
              _ =>
                'SIP over WebSocket — works on Android and Windows. Needs a server with a WSS endpoint.',
            },
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (isWss) ...[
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
          ],
          if (isNative)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                'UDP/TLS accounts run on the native Linphone engine '
                '(Linphone SDK 5.5.x on Android, 5.3.19 on Windows). '
                'One native account can be live at a time.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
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
            contentPadding: EdgeInsets.zero,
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
              if (_account.port < 1 || _account.port > 65535) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                    content: Text('Port must be between 1 and 65535.')));
                return;
              }
              // When editing and the password field is empty, keep the
              // stored password instead of clearing it.
              final state = context.read<AppState>();
              final String? err;
              if (!isNew && _password.text.isEmpty) {
                err = await state.addOrUpdateAccountKeepPassword(_account);
              } else {
                err = await state.addOrUpdateAccount(_account, _password.text);
              }
              if (err != null) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context)
                      .showSnackBar(SnackBar(content: Text(err)));
                }
                return;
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
