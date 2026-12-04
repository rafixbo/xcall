import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../models.dart';
import '../services/app_state.dart';
import '../widgets/ui.dart';

class DialpadScreen extends StatefulWidget {
  const DialpadScreen({super.key, required this.onNavigateToRecents});
  final VoidCallback onNavigateToRecents;

  @override
  State<DialpadScreen> createState() => DialpadScreenState();
}

class DialpadScreenState extends State<DialpadScreen> {
  final TextEditingController _number = TextEditingController();

  @override
  void dispose() {
    _number.dispose();
    super.dispose();
  }

  void appendDigit(String d) {
    setState(() => _number.text += d);
  }

  void backspace() {
    if (_number.text.isNotEmpty) {
      setState(() => _number.text =
          _number.text.substring(0, _number.text.length - 1));
    }
  }

  void clear() => setState(() => _number.clear());

  /// Called by the shell's keyboard shortcut (Enter) to place a call.
  Future<void> callCurrent() => _call();

  Future<void> _call({bool video = false}) async {
    final state = context.read<AppState>();
    final err = await state.dial(_number.text, video: video);
    if (err != null && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(err)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final account = state.activeAccount;
    final query = _number.text;
    final suggestions = query.isEmpty
        ? <CallRecord>[]
        : state.recents
            .where((r) =>
                r.number.contains(query) ||
                (r.name ?? '').toLowerCase().contains(query.toLowerCase()))
            .take(3)
            .toList();
    final favorites =
        state.localContacts.where((c) => c.favorite).toList();
    final wide = MediaQuery.of(context).size.width > 700;

    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          child: Column(
            children: [
              // Account chip
              Row(
                children: [
                  const XLogo(size: 30),
                  const Spacer(),
                  if (state.demoMode)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: XColors.amber.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                            color: XColors.amber.withValues(alpha: 0.5)),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.science,
                              size: 14, color: XColors.amber),
                          SizedBox(width: 4),
                          Text('DEMO MODE',
                              style: TextStyle(
                                  color: XColors.amber,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 11)),
                        ],
                      ),
                    ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: _AccountChip(
                      account: account,
                      regState: account == null
                          ? null
                          : state.regStates[account.id],
                      onTap: () => _showAccountPicker(context),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (state.dnd)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: XColors.danger.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.do_not_disturb_on,
                          size: 16, color: XColors.danger),
                      SizedBox(width: 6),
                      Expanded(
                        child: Text(
                            'Do Not Disturb is on — incoming calls are declined',
                            style: TextStyle(
                                color: XColors.danger,
                                fontWeight: FontWeight.w600)),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 10),
              // Number display
              Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                decoration: BoxDecoration(
                  color: Theme.of(context).cardColor,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                      color: Theme.of(context).dividerColor.withValues(alpha: 0.7)),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha:
                          Theme.of(context).brightness == Brightness.dark
                              ? 0.28
                              : 0.05),
                      blurRadius: 16,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _number.text.isEmpty ? 'Enter number or SIP address' : _number.text,
                        style: TextStyle(
                          fontSize: 34,
                          fontWeight: FontWeight.w300,
                          letterSpacing: -0.5,
                          color: _number.text.isEmpty
                              ? Theme.of(context).hintColor
                              : null,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Paste',
                      icon: const Icon(Icons.content_paste_rounded),
                      onPressed: () async {
                        final data = await Clipboard.getData('text/plain');
                        final text = data?.text?.trim() ?? '';
                        if (text.isNotEmpty) setState(() => _number.text = text);
                      },
                    ),
                    if (_number.text.isNotEmpty)
                      IconButton(
                        tooltip: 'Backspace',
                        icon: const Icon(Icons.backspace_outlined),
                        onPressed: backspace,
                        onLongPress: clear,
                      ),
                  ],
                ),
              ),
              if (suggestions.isNotEmpty) ...[
                const SizedBox(height: 10),
                ...suggestions.map((r) => ListTile(
                      dense: true,
                      leading: XAvatar(
                          name: r.name ?? r.number, size: 38),
                      title: Text(r.name ?? r.number),
                      subtitle: Text(r.number),
                      trailing: const Icon(Icons.call, color: XColors.emerald),
                      onTap: () => setState(() => _number.text = r.number),
                    )),
              ],
              if (favorites.isNotEmpty && query.isEmpty) ...[
                const SizedBox(height: 14),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text('Speed dial',
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w800, letterSpacing: 0.5)),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 84,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: favorites.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 12),
                    itemBuilder: (context, i) {
                      final c = favorites[i];
                      return InkWell(
                        onTap: () => setState(() => _number.text = c.number),
                        onLongPress: () => _call(),
                        borderRadius: BorderRadius.circular(16),
                        child: Column(
                          children: [
                            XAvatar(name: c.name, size: 52),
                            const SizedBox(height: 4),
                            SizedBox(
                              width: 64,
                              child: Text(c.name.split(' ').first,
                                  textAlign: TextAlign.center,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 11)),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
              const SizedBox(height: 14),
              // Keypad
              _KeyRow(keys: const [
                ('1', ''),
                ('2', 'ABC'),
                ('3', 'DEF'),
              ], onTap: appendDigit),
              const SizedBox(height: 12),
              _KeyRow(keys: const [
                ('4', 'GHI'),
                ('5', 'JKL'),
                ('6', 'MNO'),
              ], onTap: appendDigit),
              const SizedBox(height: 12),
              _KeyRow(keys: const [
                ('7', 'PQRS'),
                ('8', 'TUV'),
                ('9', 'WXYZ'),
              ], onTap: appendDigit),
              const SizedBox(height: 12),
              _KeyRow(
                keys: const [
                  ('*', ''),
                  ('0', '+'),
                  ('#', ''),
                ],
                onTap: appendDigit,
                onLongPressZero: () => appendDigit('+'),
              ),
              const SizedBox(height: 18),
              // Call buttons
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _CallButton(
                    icon: Icons.videocam_rounded,
                    color: XColors.emerald,
                    iconColor: Colors.white,
                    label: 'Video',
                    muted: true,
                    onTap: () => _call(video: true),
                  ),
                  const SizedBox(width: 24),
                  _CallButton(
                    icon: Icons.phone_rounded,
                    color: XColors.emerald,
                    iconColor: Colors.white,
                    label: 'Call',
                    big: true,
                    onTap: () => _call(),
                  ),
                  const SizedBox(width: 24),
                  _CallButton(
                    icon: Icons.history_rounded,
                    color: XColors.emerald,
                    iconColor: Colors.white,
                    label: 'Recents',
                    muted: true,
                    onTap: widget.onNavigateToRecents,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                wide
                    ? 'Keyboard: type digits · Enter to call · Esc to end a call'
                    : 'Tap a key, or long-press 0 for +',
                style: TextStyle(
                    color: Theme.of(context).hintColor, fontSize: 12),
              ),
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }

  void _showAccountPicker(BuildContext context) {
    final state = context.read<AppState>();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(
                title: Text('Call from account',
                    style: TextStyle(fontWeight: FontWeight.w800))),
            if (state.accounts.isEmpty)
              const ListTile(
                  title: Text('No SIP accounts yet'),
                  subtitle: Text('Add one in Settings → Accounts')),
            ...state.accounts.map((a) => ListTile(
                  leading: StatusDot(
                      color: _regDotColor(state.regStates[a.id])),
                  title: Text(a.displayName),
                  subtitle: Text('${a.username}@${a.domain}'),
                  trailing: state.activeAccountId == a.id
                      ? const Icon(Icons.check, color: XColors.emerald)
                      : null,
                  onTap: () {
                    state.setActiveAccount(a.id);
                    Navigator.pop(context);
                  },
                )),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

Color _regDotColor(RegState? s) {
  return switch (s) {
    RegState.registered => XColors.emerald,
    RegState.registering => XColors.amber,
    RegState.failed => XColors.danger,
    RegState.standby => Colors.grey,
    _ => Colors.grey,
  };
}

class _AccountChip extends StatelessWidget {
  const _AccountChip({required this.account, required this.regState, required this.onTap});
  final SipAccount? account;
  final RegState? regState;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: dark ? XColors.darkSurface : Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
              color: dark ? XColors.darkBorder : XColors.lightBorder),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            StatusDot(color: _regDotColor(regState)),
            const SizedBox(width: 7),
            Text(
              account == null
                  ? 'No account'
                  : '${account!.displayName} · ${regState?.label ?? ''}',
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
              overflow: TextOverflow.ellipsis,
              maxLines: 1,
            ),
            const SizedBox(width: 4),
            const Icon(Icons.keyboard_arrow_down, size: 16),
          ],
        ),
      ),
    );
  }
}

class _KeyRow extends StatelessWidget {
  const _KeyRow(
      {required this.keys, required this.onTap, this.onLongPressZero});
  final List<(String, String)> keys;
  final void Function(String) onTap;
  final VoidCallback? onLongPressZero;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: keys.map((k) {
        return DialKey(
          label: k.$1,
          sub: k.$2.isEmpty ? null : k.$2,
          big: MediaQuery.of(context).size.width > 700,
          onTap: () => onTap(k.$1),
          onLongPress:
              k.$1 == '0' && onLongPressZero != null ? onLongPressZero : null,
        );
      }).toList(),
    );
  }
}

class _CallButton extends StatelessWidget {
  const _CallButton({
    required this.icon,
    required this.color,
    required this.iconColor,
    required this.label,
    required this.onTap,
    this.big = false,
    this.muted = false,
  });
  final IconData icon;
  final Color color;
  final Color iconColor;
  final String label;
  final VoidCallback onTap;
  final bool big;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final bg =
        muted ? (dark ? XColors.darkSurface : Colors.white) : color;
    final fg = muted
        ? Theme.of(context).textTheme.bodyLarge?.color ?? Colors.white
        : iconColor;
    return Column(
      children: [
        XPressable(
          onTap: () {
            HapticFeedback.mediumImpact();
            onTap();
          },
          child: Container(
            width: big ? 76 : 60,
            height: big ? 76 : 60,
            decoration: BoxDecoration(
              color: bg,
              shape: BoxShape.circle,
              border: Border.all(
                color: muted
                    ? Theme.of(context).dividerColor
                    : Colors.transparent,
              ),
              boxShadow: [
                BoxShadow(
                  color: (muted ? Colors.black : color)
                      .withValues(alpha: dark ? 0.3 : 0.12),
                  blurRadius: 14,
                  offset: const Offset(0, 5),
                ),
              ],
            ),
            child: Icon(icon, color: fg, size: big ? 34 : 26),
          ),
        ),
        const SizedBox(height: 5),
        Text(label, style: const TextStyle(fontSize: 11)),
      ],
    );
  }
}
