import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../models.dart';
import '../services/app_state.dart';
import '../widgets/ui.dart';

class RecentsScreen extends StatefulWidget {
  const RecentsScreen({super.key, required this.onCall});
  final void Function(String number) onCall;

  @override
  State<RecentsScreen> createState() => _RecentsScreenState();
}

class _RecentsScreenState extends State<RecentsScreen> {
  bool _missedOnly = false;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final items = _missedOnly
        ? state.recents
            .where((r) => r.direction == CallDirection.missed)
            .toList()
        : state.recents;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Recents',
            style: TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          IconButton(
            tooltip: 'Export history (CSV)',
            icon: const Icon(Icons.file_download_outlined),
            onPressed: () async {
              try {
                final path = await state.exportHistory();
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                    content: Text('Call history exported to $path'),
                    // The path is inside the app's private documents
                    // folder — offer to copy it, since the user cannot
                    // browse there.
                    action: SnackBarAction(
                      label: 'Copy path',
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: path));
                      },
                    ),
                  ));
                }
              } catch (e) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                      content: Text('Export failed: $e')));
                }
              }
            },
          ),
          PopupMenuButton<String>(
            onSelected: (v) async {
              if (v == 'clear') {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (context) => AlertDialog(
                    title: const Text('Clear all recents?'),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(context, false),
                          child: const Text('Cancel')),
                      FilledButton(
                          onPressed: () => Navigator.pop(context, true),
                          child: const Text('Clear')),
                    ],
                  ),
                );
                if (ok == true) state.clearRecents();
              }
            },
            itemBuilder: (context) => const [
              PopupMenuItem(value: 'clear', child: Text('Clear all')),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Row(
              children: [
                ChoiceChip(
                  label: const Text('All'),
                  selected: !_missedOnly,
                  onSelected: (_) => setState(() => _missedOnly = false),
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: Text('Missed (${state.missedCount})'),
                  selected: _missedOnly,
                  onSelected: (_) => setState(() => _missedOnly = true),
                ),
                const Spacer(),
                if (state.demoMode)
                  const Chip(
                    label: Text('DEMO', style: TextStyle(fontSize: 11)),
                    backgroundColor: XColors.amber,
                    labelStyle: TextStyle(color: Colors.black),
                  ),
              ],
            ),
          ),
          Expanded(
            child: items.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.call_missed_outgoing,
                            size: 56,
                            color: Theme.of(context).hintColor),
                        const SizedBox(height: 10),
                        Text(
                          _missedOnly ? 'No missed calls' : 'No calls yet',
                          style: TextStyle(
                              color: Theme.of(context).hintColor,
                              fontSize: 16),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Calls you make or receive will show up here.',
                          style: TextStyle(
                              color: Theme.of(context).hintColor,
                              fontSize: 13),
                        ),
                      ],
                    ),
                  )
                : ListView.builder(
                    itemCount: items.length,
                    itemBuilder: (context, i) {
                      final r = items[i];
                      final icon = switch (r.direction) {
                        CallDirection.incoming =>
                          Icons.call_received_rounded,
                        CallDirection.outgoing => Icons.call_made_rounded,
                        CallDirection.missed => Icons.call_missed_rounded,
                      };
                      final color = switch (r.direction) {
                        CallDirection.incoming => XColors.emerald,
                        CallDirection.outgoing => Colors.blue,
                        CallDirection.missed => XColors.danger,
                      };
                      return Stagger(
                        index: i,
                        child: Dismissible(
                        key: ValueKey(r.id),
                        direction: DismissDirection.endToStart,
                        background: Container(
                          color: XColors.emerald,
                          alignment: Alignment.centerRight,
                          padding: const EdgeInsets.only(right: 20),
                          child: const Icon(Icons.call, color: Colors.white),
                        ),
                        confirmDismiss: (dir) async {
                          widget.onCall(r.number);
                          return false; // swipe-to-call, don't delete
                        },
                        child: ListTile(
                          leading: XAvatar(name: r.name ?? r.number, size: 46),
                          title: Text(
                            r.name ?? r.number,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            '${r.number}${r.durationSeconds > 0 ? ' · ${fmtDuration(r.durationSeconds)}' : ''}${r.note != null ? ' · ${r.note}' : ''}',
                          ),
                          trailing: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Icon(icon, color: color, size: 20),
                              const SizedBox(height: 2),
                              Text(fmtTimeAgo(r.time),
                                  style: TextStyle(
                                      fontSize: 11,
                                      color: Theme.of(context).hintColor)),
                            ],
                          ),
                          onTap: () => widget.onCall(r.number),
                          onLongPress: () async {
                            final ok = await showDialog<bool>(
                              context: context,
                              builder: (context) => AlertDialog(
                                title: const Text('Delete this call?'),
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
                            if (ok == true) state.deleteRecent(r.id);
                          },
                        ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
