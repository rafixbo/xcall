import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'screens/call_screen.dart';
import 'screens/contacts_screen.dart';
import 'screens/dialpad_screen.dart';
import 'screens/messages_screen.dart';
import 'screens/recents_screen.dart';
import 'screens/settings_screen.dart';
import 'services/app_state.dart';
import 'widgets/ui.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final state = AppState();
  runApp(
    ChangeNotifierProvider<AppState>.value(
      value: state,
      child: const XCallApp(),
    ),
  );
  // Async init (permissions, push, SIP registration) — the UI shows a
  // loading screen until ready.
  state.init();
}

class XCallApp extends StatelessWidget {
  const XCallApp({super.key});

  @override
  Widget build(BuildContext context) {
    final dark = context.watch<AppState>().darkMode;
    return MaterialApp(
      title: 'XCALL',
      debugShowCheckedModeBanner: false,
      theme: xcallTheme(dark),
      home: const Shell(),
    );
  }
}

class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int _tab = 0;
  final GlobalKey<DialpadScreenState> _dialpadKey =
      GlobalKey<DialpadScreenState>();

  Future<void> _dialNumber(String number) async {
    final state = context.read<AppState>();
    final err = await state.dial(number);
    if (err != null && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(err)));
    }
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final state = context.read<AppState>();
    // Esc ends the current call.
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      if (state.currentCall != null) {
        state.endCurrent();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    if (_tab != 0) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      _dialpadKey.currentState?.callCurrent();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.backspace) {
      _dialpadKey.currentState?.backspace();
      return KeyEventResult.handled;
    }
    final label = event.character;
    if (label != null && RegExp(r'^[0-9*#]$').hasMatch(label)) {
      _dialpadKey.currentState?.appendDigit(label);
      return KeyEventResult.handled;
    }
    if (label == '+') {
      _dialpadKey.currentState?.appendDigit('+');
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final wide = MediaQuery.of(context).size.width > 700;
    final inCall = state.currentCall != null;

    final pages = [
      DialpadScreen(
        key: _dialpadKey,
        onNavigateToRecents: () => setState(() => _tab = 1),
      ),
      RecentsScreen(onCall: _dialNumber),
      ContactsScreen(
        onCall: _dialNumber,
        onMessage: (number) {
          Navigator.push(
              context,
              MaterialPageRoute<void>(
                  builder: (_) => ConversationScreen(peer: number)));
        },
      ),
      MessagesScreen(onCall: _dialNumber),
      const SettingsScreen(),
    ];

    final destinations = [
      const NavigationDestination(
          icon: Icon(Icons.dialpad_rounded), label: 'Dialpad'),
      NavigationDestination(
        icon: Badge(
          label: Text('${state.missedCount}'),
          isLabelVisible: state.missedCount > 0,
          child: const Icon(Icons.history_rounded),
        ),
        label: 'Recents',
      ),
      const NavigationDestination(
          icon: Icon(Icons.contacts_rounded), label: 'Contacts'),
      NavigationDestination(
        icon: Badge(
          label: Text('${state.unreadMessages}'),
          isLabelVisible: state.unreadMessages > 0,
          child: const Icon(Icons.message_rounded),
        ),
        label: 'Messages',
      ),
      const NavigationDestination(
          icon: Icon(Icons.settings_rounded), label: 'Settings'),
    ];

    final body = Focus(
      autofocus: true,
      onKeyEvent: _onKey,
      child: Stack(
        children: [
          if (!state.ready)
            const Center(child: CircularProgressIndicator())
          else
            Row(
              children: [
                if (wide)
                  NavigationRail(
                    selectedIndex: _tab,
                    onDestinationSelected: (i) => setState(() => _tab = i),
                    labelType: NavigationRailLabelType.all,
                    leading: const Padding(
                      padding: EdgeInsets.symmetric(vertical: 16),
                      child: XLogo(size: 36, showWordmark: false),
                    ),
                    destinations: destinations
                        .map((d) => NavigationRailDestination(
                              icon: d.icon,
                              label: Text(d.label),
                            ))
                        .toList(),
                  ),
                Expanded(child: pages[_tab]),
              ],
            ),
          // Full-screen call overlay (incoming + in-call).
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 250),
            child: inCall
                ? const Positioned.fill(child: CallScreen())
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );

    return Scaffold(
      body: body,
      bottomNavigationBar: wide || !state.ready
          ? null
          : NavigationBar(
              selectedIndex: _tab,
              onDestinationSelected: (i) => setState(() => _tab = i),
              destinations: destinations,
            ),
    );
  }
}
