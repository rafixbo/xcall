import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models.dart';
import '../services/app_state.dart';
import '../widgets/ui.dart';

class MessagesScreen extends StatefulWidget {
  const MessagesScreen({super.key, required this.onCall});
  final void Function(String number) onCall;

  @override
  State<MessagesScreen> createState() => _MessagesScreenState();
}

class _MessagesScreenState extends State<MessagesScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 3, vsync: this);

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Messages',
            style: TextStyle(fontWeight: FontWeight.w800)),
        bottom: TabBar(
          controller: _tabs,
          tabs: [
            Tab(
                text: state.unreadMessages > 0
                    ? 'Chats (${state.unreadMessages})'
                    : 'Chats'),
            Tab(
                text: state.voicemailWaiting
                    ? 'Voicemail (${state.voicemailUnread})'
                    : 'Voicemail'),
            Tab(
                text: state.unreadNotifications > 0
                    ? 'Alerts (${state.unreadNotifications})'
                    : 'Alerts'),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'New message',
            icon: const Icon(Icons.edit_rounded),
            onPressed: () => _showNewMessage(context),
          ),
        ],
      ),
      body: TabBarView(
        controller: _tabs,
        children: [
          _ChatsTab(onCall: widget.onCall),
          _VoicemailTab(onCall: widget.onCall),
          const _AlertsTab(),
        ],
      ),
    );
  }

  void _showNewMessage(BuildContext context) {
    final peer = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('New message'),
        content: TextField(
          controller: peer,
          keyboardType: TextInputType.phone,
          decoration: const InputDecoration(
            labelText: 'To (number or SIP address)',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              Navigator.pop(context);
              if (peer.text.trim().isNotEmpty) {
                Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                        builder: (_) =>
                            ConversationScreen(peer: peer.text.trim())));
              }
            },
            child: const Text('Open'),
          ),
        ],
      ),
    );
  }
}

class _ChatsTab extends StatelessWidget {
  const _ChatsTab({required this.onCall});
  final void Function(String number) onCall;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    if (state.threads.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.chat_bubble_outline,
                  size: 56, color: Theme.of(context).hintColor),
              const SizedBox(height: 10),
              const Text('No messages yet',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              Text(
                'SIP MESSAGE chats appear here when your account/server supports SIP MESSAGE. Carrier SMS is not in v1 (see the note below).',
                textAlign: TextAlign.center,
                style: TextStyle(color: Theme.of(context).hintColor),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: XColors.amber.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Text(
                  'Note: carrier SMS (mobile-network texting) is NOT in v1 — it needs telephony permission and a carrier plan. SIP MESSAGE over your PBX is what v1 sends.',
                  style: TextStyle(fontSize: 13),
                ),
              ),
            ],
          ),
        ),
      );
    }
    return ListView.builder(
      itemCount: state.threads.length,
      itemBuilder: (context, i) {
        final t = state.threads[i];
        final last = t.messages.isEmpty ? null : t.messages.last;
        return Stagger(
          index: i,
          child: ListTile(
          leading: XAvatar(name: t.peerName ?? t.peer, size: 48),
          title: Text(t.peerName ?? t.peer,
              style: const TextStyle(fontWeight: FontWeight.w600)),
          subtitle: Text(
            last == null ? '' : last.body,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (last != null)
                Text(fmtTimeAgo(last.time),
                    style: TextStyle(
                        fontSize: 11, color: Theme.of(context).hintColor)),
              if (t.unread > 0)
                Container(
                  margin: const EdgeInsets.only(top: 4),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: const BoxDecoration(
                      color: XColors.emerald, shape: BoxShape.circle),
                  child: Text('${t.unread}',
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w800)),
                ),
            ],
          ),
          onTap: () {
            state.markThreadRead(t.id);
            Navigator.push(
                context,
                MaterialPageRoute<void>(
                    builder: (_) => ConversationScreen(peer: t.peer)));
          },
          ),
        );
      },
    );
  }
}

class ConversationScreen extends StatefulWidget {
  const ConversationScreen({super.key, required this.peer});
  final String peer;

  @override
  State<ConversationScreen> createState() => _ConversationScreenState();
}

class _ConversationScreenState extends State<ConversationScreen> {
  final TextEditingController _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final thread = state.findThread(widget.peer);
    final messages = thread?.messages ?? <ChatMsg>[];
    final registered = state.accounts.any(
        (a) => state.regStates[a.id] == RegState.registered);
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(thread?.peerName ?? widget.peer,
                style: const TextStyle(fontWeight: FontWeight.w800)),
            Text(
              registered
                  ? 'SIP MESSAGE · via ${state.activeAccount?.username ?? 'account'}'
                  : 'No registered account — messages will fail to send',
              style: const TextStyle(fontSize: 12),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Call',
            icon: const Icon(Icons.call, color: XColors.emerald),
            onPressed: () async {
              // Await the result: previously the error was discarded and
              // the screen popped with no call and no explanation.
              final err =
                  await context.read<AppState>().dial(widget.peer);
              if (err != null) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context)
                      .showSnackBar(SnackBar(content: Text(err)));
                }
              } else if (context.mounted) {
                Navigator.pop(context);
              }
            },
          ),
        ],
      ),
      body: Column(
        children: [
          if (!registered)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              color: XColors.amber.withValues(alpha: 0.15),
              child: const Text(
                'No SIP account is registered. SIP MESSAGE needs a registered account and a server that supports MESSAGE.',
                style: TextStyle(fontSize: 13),
              ),
            ),
          Expanded(
            child: messages.isEmpty
                ? const Center(child: Text('No messages yet — say hi!'))
                : ListView.builder(
                    reverse: true,
                    padding: const EdgeInsets.all(16),
                    itemCount: messages.length,
                    itemBuilder: (context, i) {
                      final m = messages[messages.length - 1 - i];
                      final dark =
                          Theme.of(context).brightness == Brightness.dark;
                      final bubble = Align(
                        alignment: m.outgoing
                            ? Alignment.centerRight
                            : Alignment.centerLeft,
                        child: Container(
                          margin: const EdgeInsets.symmetric(vertical: 4),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 10),
                          constraints: BoxConstraints(
                              maxWidth:
                                  MediaQuery.of(context).size.width * 0.75),
                          decoration: BoxDecoration(
                            color: m.outgoing
                                ? XColors.emerald
                                : (dark
                                    ? XColors.darkCard
                                    : Colors.white),
                            border: Border.all(
                              color: m.outgoing
                                  ? Colors.transparent
                                  : Theme.of(context)
                                      .dividerColor
                                      .withValues(alpha: 0.7),
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(
                                    alpha: dark ? 0.25 : 0.05),
                                blurRadius: 10,
                                offset: const Offset(0, 3),
                              ),
                            ],
                            borderRadius: BorderRadius.circular(18).copyWith(
                              bottomRight: m.outgoing
                                  ? const Radius.circular(4)
                                  : null,
                              bottomLeft: !m.outgoing
                                  ? const Radius.circular(4)
                                  : null,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(m.body,
                                  style: TextStyle(
                                      color: m.outgoing
                                          ? Colors.white
                                          : null,
                                      fontSize: 15)),
                              const SizedBox(height: 3),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    '${m.time.hour.toString().padLeft(2, '0')}:${m.time.minute.toString().padLeft(2, '0')}',
                                    style: TextStyle(
                                        fontSize: 10,
                                        color: m.outgoing
                                            ? Colors.white70
                                            : Theme.of(context).hintColor),
                                  ),
                                  if (m.outgoing) ...[
                                    const SizedBox(width: 4),
                                    Icon(
                                      m.status == MsgStatus.failed
                                          ? Icons.error_outline
                                          : m.status == MsgStatus.sending
                                              ? Icons.schedule
                                              : Icons.done_all,
                                      size: 13,
                                      color: m.status == MsgStatus.failed
                                          ? Colors.yellow
                                          : Colors.white70,
                                    ),
                                  ],
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                      // A failed message used to show a yellow icon that
                      // did nothing on tap — the only recovery was
                      // retyping the whole message. Tap it for Retry /
                      // Delete.
                      if (m.status != MsgStatus.failed || thread == null) {
                        return bubble;
                      }
                      return GestureDetector(
                        onTap: () => _showFailedActions(context, thread, m),
                        child: bubble,
                      );
                    },
                  ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _text,
                      decoration: InputDecoration(
                        hintText: 'Message…',
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(24)),
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 10),
                      ),
                      onSubmitted: (_) => _send(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Material(
                    color: XColors.emerald,
                    shape: const CircleBorder(),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: _send,
                      child: const SizedBox(
                        width: 48,
                        height: 48,
                        child: Icon(Icons.send, color: Colors.white),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _send() async {
    final body = _text.text.trim();
    if (body.isEmpty) return;
    _text.clear();
    final err = await context.read<AppState>().sendMessage(widget.peer, body);
    if (err != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
    }
  }

  void _showFailedActions(
      BuildContext context, ChatThread thread, ChatMsg msg) {
    showModalBottomSheet<void>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.error_outline, color: Colors.yellow),
              title: const Text('Message failed to send'),
              subtitle: Text(msg.body, maxLines: 2),
            ),
            ListTile(
              leading: const Icon(Icons.refresh_rounded),
              title: const Text('Retry sending'),
              onTap: () async {
                final state = context.read<AppState>();
                Navigator.pop(context);
                await state.deleteMessage(thread.id, msg.id);
                final err =
                    await state.sendMessage(widget.peer, msg.body);
                if (err != null && context.mounted) {
                  ScaffoldMessenger.of(context)
                      .showSnackBar(SnackBar(content: Text(err)));
                }
              },
            ),
            ListTile(
              leading:
                  const Icon(Icons.delete_outline, color: XColors.danger),
              title: const Text('Delete message',
                  style: TextStyle(color: XColors.danger)),
              onTap: () async {
                await context
                    .read<AppState>()
                    .deleteMessage(thread.id, msg.id);
                if (context.mounted) Navigator.pop(context);
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

class _VoicemailTab extends StatelessWidget {
  const _VoicemailTab({required this.onCall});
  final void Function(String number) onCall;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final account = state.activeAccount;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: Theme.of(context).cardColor,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
                color: Theme.of(context).dividerColor.withValues(alpha: 0.4)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: const BoxDecoration(
                      color: XColors.emerald,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.voicemail,
                        color: Colors.white, size: 26),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          state.voicemailWaiting
                              ? 'You have voicemail'
                              : 'No new voicemail',
                          style: const TextStyle(
                              fontSize: 17, fontWeight: FontWeight.w800),
                        ),
                        Text(
                          state.voicemailWaiting
                              ? '${state.voicemailUnread} unread message(s) (MWI)'
                              : 'MWI (Message Waiting Indication) will light up here when your PBX reports it.',
                          style: TextStyle(
                              color: Theme.of(context).hintColor),
                        ),
                      ],
                    ),
                  ),
                  if (state.voicemailWaiting)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 5),
                      decoration: const BoxDecoration(
                          color: XColors.danger, shape: BoxShape.circle),
                      child: Text('${state.voicemailUnread}',
                          style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w800)),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () async {
                  final err = await state.dialVoicemail();
                  if (err != null && context.mounted) {
                    ScaffoldMessenger.of(context)
                        .showSnackBar(SnackBar(content: Text(err)));
                  }
                },
                icon: const Icon(Icons.phone),
                label: const Text('Dial voicemail'),
              ),
              if (state.voicemailWaiting)
                TextButton(
                  onPressed: state.clearVoicemailFlag,
                  child: const Text('Mark as listened'),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'Voicemail number: ${account?.voicemailNumber.isEmpty == true ? 'not set' : account?.voicemailNumber ?? '—'}',
          style: TextStyle(color: Theme.of(context).hintColor),
        ),
        const SizedBox(height: 6),
        Text(
          'Set the voicemail number in Settings → Accounts → edit account. '
          'XCALL reads MWI NOTIFY from the server; if your PBX does not send MWI, the indicator stays empty — the dial button still works.',
          style: TextStyle(color: Theme.of(context).hintColor, fontSize: 13),
        ),
      ],
    );
  }
}

class _AlertsTab extends StatelessWidget {
  const _AlertsTab();

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    if (state.notifications.isEmpty) {
      return const Center(child: Text('No alerts yet.'));
    }
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              Text('${state.unreadNotifications} unread',
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              const Spacer(),
              TextButton(
                  onPressed: state.markAllNotificationsRead,
                  child: const Text('Mark all read')),
              TextButton(
                  onPressed: state.clearNotifications,
                  child: const Text('Clear')),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            itemCount: state.notifications.length,
            itemBuilder: (context, i) {
              final n = state.notifications[i];
              final icon = switch (n.kind) {
                'missed' => Icons.call_missed_rounded,
                'voicemail' => Icons.voicemail,
                'message' => Icons.message_rounded,
                'push' => Icons.notifications_active,
                _ => Icons.info_outline,
              };
              return ListTile(
                leading: CircleAvatar(
                  backgroundColor: n.read
                      ? Theme.of(context).cardColor
                      : XColors.emerald.withValues(alpha: 0.15),
                  child: Icon(icon,
                      color: n.read ? null : XColors.emerald, size: 20),
                ),
                title: Text(n.title,
                    style: TextStyle(
                        fontWeight:
                            n.read ? FontWeight.normal : FontWeight.w700)),
                subtitle: Text(n.body),
                trailing: Text(fmtTimeAgo(n.time),
                    style: TextStyle(
                        fontSize: 11, color: Theme.of(context).hintColor)),
              );
            },
          ),
        ),
      ],
    );
  }
}
