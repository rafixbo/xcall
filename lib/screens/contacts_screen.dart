import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models.dart';
import '../services/app_state.dart';
import '../widgets/ui.dart';

class ContactsScreen extends StatefulWidget {
  const ContactsScreen({super.key, required this.onCall, required this.onMessage});
  final void Function(String number) onCall;
  final void Function(String number) onMessage;

  @override
  State<ContactsScreen> createState() => _ContactsScreenState();
}

class _ContactsScreenState extends State<ContactsScreen>
    with SingleTickerProviderStateMixin {
  final TextEditingController _search = TextEditingController();
  late final TabController _tabs = TabController(length: 3, vsync: this);

  @override
  void dispose() {
    _search.dispose();
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final q = _search.text.toLowerCase();
    final local = state.localContacts
        .where((c) =>
            q.isEmpty ||
            c.name.toLowerCase().contains(q) ||
            c.number.contains(q))
        .toList();
    final phoneContacts = state.phoneContacts
        .where((c) =>
            q.isEmpty ||
            (c.displayName ?? '').toLowerCase().contains(q) ||
            c.phones.any((p) => p.number.contains(q)))
        .toList();
    final favorites =
        local.where((c) => c.favorite).toList();
    final blocked = state.blockedNumbers;

    return Scaffold(
      appBar: AppBar(
        title:
            const Text('Contacts', style: TextStyle(fontWeight: FontWeight.w800)),
        bottom: TabBar(
          controller: _tabs,
          tabs: const [
            Tab(text: 'All'),
            Tab(text: 'Favorites'),
            Tab(text: 'Blocked'),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Add contact',
            icon: const Icon(Icons.person_add_rounded),
            onPressed: () => _showAddContact(context),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
            child: TextField(
              controller: _search,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: 'Search contacts…',
                prefixIcon: const Icon(Icons.search),
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14)),
                filled: true,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Row(
              children: [
                const Icon(Icons.info_outline, size: 14),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    Platform.isWindows
                        ? 'Phone contacts are not available on Windows — XCALL contacts below are stored in-app.'
                        : 'Presence dots need server BLF support — v2. All contacts show Unknown for now.',
                    style: TextStyle(
                        fontSize: 12, color: Theme.of(context).hintColor),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: TabBarView(
              controller: _tabs,
              children: [
                _buildAllList(context, state, local, phoneContacts),
                _buildFavorites(context, state, favorites),
                _buildBlocked(context, state, blocked),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAllList(
    BuildContext context,
    AppState state,
    List<LocalContact> local,
    List<dynamic> phoneContacts,
  ) {
    if (local.isEmpty && phoneContacts.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.contacts_rounded,
                size: 56, color: Theme.of(context).hintColor),
            const SizedBox(height: 10),
            const Text('No contacts yet',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Text(
              Platform.isWindows
                  ? 'Add an XCALL contact with the + button.'
                  : 'Allow contacts permission or add an XCALL contact.',
              style: TextStyle(color: Theme.of(context).hintColor),
            ),
            const SizedBox(height: 12),
            // "Load phone contacts" is a phone-only feature — on Windows
            // it used to show "No phone contacts loaded — permission may
            // be denied.", which is the wrong cause: there is no
            // permission on Windows at all.
            if (!Platform.isWindows)
              FilledButton.icon(
                onPressed: () async {
                  await state.loadPhoneContacts();
                  if (context.mounted && state.phoneContacts.isEmpty) {
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                        content: Text(state.phoneContactsDenied
                            ? 'Contacts permission denied — enable it in system Settings, then try again.'
                            : 'No phone contacts found. Add contacts in-app instead.')));
                  }
                },
                icon: const Icon(Icons.sync),
                label: const Text('Load phone contacts'),
              ),
          ],
        ),
      );
    }
    return ListView(
      children: [
        ...local.asMap().entries.map((e) =>
            Stagger(index: e.key, child: _contactTile(context, state, e.value))),
        if (phoneContacts.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text('Phone contacts',
                style: Theme.of(context)
                    .textTheme
                    .titleSmall
                    ?.copyWith(fontWeight: FontWeight.w800)),
          ),
        ...phoneContacts.asMap().entries.map((e) {
          final c = e.value;
          final number =
              c.phones.isNotEmpty ? c.phones.first.number : '';
          final displayName = c.displayName ?? 'Unknown';
          return Stagger(
            index: local.length + e.key,
            child: ListTile(
            leading: XAvatar(name: displayName, size: 46),
            title: Text(displayName),
            subtitle: Text(number),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                    tooltip: 'Message',
                    icon: const Icon(Icons.message_outlined),
                    onPressed: number.isEmpty
                        ? null
                        : () => widget.onMessage(number)),
                IconButton(
                    tooltip: 'Call',
                    icon: const Icon(Icons.call, color: XColors.emerald),
                    onPressed: number.isEmpty
                        ? null
                        : () => widget.onCall(number)),
              ],
            ),
            ),
          );
        }),
      ],
    );
  }

  Widget _buildFavorites(
      BuildContext context, AppState state, List<LocalContact> favorites) {
    if (favorites.isEmpty) {
      return const Center(
        child: Text(
          'No favorites yet.\nStar a contact to pin it here for speed dial.',
          textAlign: TextAlign.center,
        ),
      );
    }
    return ListView(
      children: favorites.asMap().entries
          .map((e) => Stagger(index: e.key, child: _contactTile(context, state, e.value)))
          .toList(),
    );
  }

  Widget _buildBlocked(
      BuildContext context, AppState state, List<String> blocked) {
    return ListView(
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Text(
            'Calls from blocked numbers are declined automatically and logged as missed.',
            style: TextStyle(fontSize: 13),
          ),
        ),
        if (blocked.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: Text('Nobody is blocked.')),
          ),
        ...blocked.map((n) => ListTile(
              leading: const CircleAvatar(
                  backgroundColor: XColors.danger,
                  child: Icon(Icons.block, color: Colors.white, size: 20)),
              title: Text(n),
              trailing: TextButton(
                onPressed: () => state.unblockNumber(n),
                child: const Text('Unblock'),
              ),
            )),
      ],
    );
  }

  Widget _contactTile(
      BuildContext context, AppState state, LocalContact c) {
    return ListTile(
      // No presence dot: presence is always "Unknown" (no BLF in v1),
      // so the permanent grey dot was noise that looked broken.
      leading: XAvatar(name: c.name, size: 46),
      title: Text(c.name,
          style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(c.number),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: c.favorite ? 'Remove favorite' : 'Favorite (speed dial)',
            icon: Icon(
              c.favorite ? Icons.star : Icons.star_border,
              color: c.favorite ? XColors.amber : null,
            ),
            onPressed: () => state.toggleFavorite(c.id),
          ),
          IconButton(
            tooltip: 'Message',
            icon: const Icon(Icons.message_outlined),
            onPressed: () => widget.onMessage(c.number),
          ),
          IconButton(
            tooltip: 'Call',
            icon: const Icon(Icons.call, color: XColors.emerald),
            onPressed: () => widget.onCall(c.number),
          ),
          PopupMenuButton<String>(
            onSelected: (v) async {
              if (v == 'block') {
                await state.blockNumber(c.number);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('${c.name} blocked')));
                }
              } else if (v == 'delete') {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (context) => AlertDialog(
                    title: const Text('Delete contact?'),
                    content: Text('Delete ${c.name} (${c.number})?'),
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
                if (ok == true) await state.deleteLocalContact(c.id);
              }
            },
            itemBuilder: (context) => const [
              PopupMenuItem(value: 'block', child: Text('Block number')),
              PopupMenuItem(value: 'delete', child: Text('Delete contact')),
            ],
          ),
        ],
      ),
    );
  }

  void _showAddContact(BuildContext context) {
    final name = TextEditingController();
    final number = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Add contact'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
                controller: name,
                decoration: const InputDecoration(labelText: 'Name')),
            const SizedBox(height: 10),
            TextField(
                controller: number,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                    labelText: 'Number or SIP address')),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              if (name.text.trim().isEmpty || number.text.trim().isEmpty) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                    content: Text('Name and number are both required.')));
                return;
              }
              await context
                  .read<AppState>()
                  .addLocalContact(name.text.trim(), number.text.trim());
              if (context.mounted) Navigator.pop(context);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }
}
