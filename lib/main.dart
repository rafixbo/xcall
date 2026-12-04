import 'dart:async';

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
  bool _loadingSlow = false;
  Timer? _loadingTimer;

  @override
  void initState() {
    super.initState();
    // If init() stalls (storage / push hangs), the bare spinner used to
    // spin forever with no message and no way out. After 15 s, offer
    // a Retry instead.
    _loadingTimer = Timer(const Duration(seconds: 15), () {
      if (mounted && !context.read<AppState>().ready) {
        setState(() => _loadingSlow = true);
      }
    });
  }

  @override
  void dispose() {
    _loadingTimer?.cancel();
    super.dispose();
  }

  Future<void> _dialNumber(String number) async {
    final state = context.read<AppState>();
    String? err;
    try {
      err = await state.dial(number);
    } catch (e) {
      err = 'Could not place the call: $e';
    }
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

    // Tab content cross-fades + rises slightly (250ms easeOutCubic) instead
    // of snapping — part of the v1.1 smoothness pass.
    final tabBody = AnimatedSwitcher(
      duration: const Duration(milliseconds: 250),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) {
        final curved =
            CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.015),
              end: Offset.zero,
            ).animate(curved),
            child: child,
          ),
        );
      },
      child: KeyedSubtree(key: ValueKey<int>(_tab), child: pages[_tab]),
    );

    final body = Focus(
      autofocus: true,
      onKeyEvent: _onKey,
      child: Stack(
        children: [
          if (!state.ready)
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(),
                  if (_loadingSlow) ...[
                    const SizedBox(height: 20),
                    const Text('Still loading…',
                        style: TextStyle(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    const Text(
                      'Startup is taking longer than usual. Check the connection and try again.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 14),
                    FilledButton(
                      onPressed: () {
                        setState(() => _loadingSlow = false);
                        _loadingTimer?.cancel();
                        _loadingTimer =
                            Timer(const Duration(seconds: 15), () {
                          if (mounted &&
                              !context.read<AppState>().ready) {
                            setState(() => _loadingSlow = true);
                          }
                        });
                        context.read<AppState>().init();
                      },
                      child: const Text('Retry loading'),
                    ),
                  ],
                ],
              ),
            )
          else
            Row(
              children: [
                if (wide)
                  NavigationRail(
                    selectedIndex: _tab,
                    onDestinationSelected: (i) => setState(() => _tab = i),
                    labelType: NavigationRailLabelType.all,
                    minWidth: 84,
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
                // Wide screens: content stays centred at a readable width.
                Expanded(
                  child: wide
                      ? Center(
                          child: ConstrainedBox(
                            constraints:
                                const BoxConstraints(maxWidth: 860),
                            child: tabBody,
                          ),
                        )
                      : tabBody,
                ),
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
