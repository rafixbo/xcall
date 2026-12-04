import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class XColors {
  static const emerald = Color(0xFF10B981);
  static const emeraldDark = Color(0xFF0B8A5F);
  static const danger = Color(0xFFEF4444);
  static const amber = Color(0xFFF59E0B);
  static const darkBg = Color(0xFF0B0F14);
  static const darkSurface = Color(0xFF141B24);
  static const darkCard = Color(0xFF1B2531);
  static const darkBorder = Color(0xFF2A3646);
  static const lightBg = Color(0xFFF4F6F8);
  static const lightSurface = Colors.white;
  static const lightBorder = Color(0xFFE2E8F0);
}

ThemeData xcallTheme(bool dark) {
  final scheme = ColorScheme.fromSeed(
    seedColor: XColors.emerald,
    brightness: dark ? Brightness.dark : Brightness.light,
  );
  final base = ThemeData(
    useMaterial3: true,
    brightness: dark ? Brightness.dark : Brightness.light,
    colorScheme: scheme.copyWith(
      primary: XColors.emerald,
      secondary: XColors.emerald,
      error: XColors.danger,
    ),
    scaffoldBackgroundColor: dark ? XColors.darkBg : XColors.lightBg,
    cardColor: dark ? XColors.darkCard : XColors.lightSurface,
    appBarTheme: AppBarTheme(
      backgroundColor: dark ? XColors.darkBg : XColors.lightBg,
      elevation: 0,
      centerTitle: false,
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
  return base.copyWith(
    textTheme: base.textTheme.apply(
      bodyColor: dark ? Colors.white : const Color(0xFF0F172A),
      displayColor: dark ? Colors.white : const Color(0xFF0F172A),
    ),
  );
}

/// Round avatar with initials — the XCALL phone-wave mark is drawn as a
/// small badge on top when [showMark] is true.
class XAvatar extends StatelessWidget {
  const XAvatar({super.key, required this.name, this.size = 52, this.showMark = false});
  final String name;
  final double size;
  final bool showMark;

  @override
  Widget build(BuildContext context) {
    final initials = _initials(name);
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: XColors.emerald.withValues(alpha: 0.16),
            shape: BoxShape.circle,
            border: Border.all(
                color: XColors.emerald.withValues(alpha: 0.45), width: 1.5),
          ),
          alignment: Alignment.center,
          child: Text(
            initials,
            style: TextStyle(
              color: XColors.emerald,
              fontWeight: FontWeight.w800,
              fontSize: size * 0.36,
            ),
          ),
        ),
        if (showMark)
          Positioned(
            right: -2,
            bottom: -2,
            child: Container(
              width: size * 0.34,
              height: size * 0.34,
              decoration: BoxDecoration(
                color: XColors.emerald,
                shape: BoxShape.circle,
                border: Border.all(
                    color: dark ? XColors.darkBg : Colors.white, width: 2),
              ),
              child: Icon(Icons.phone_in_talk,
                  size: size * 0.18, color: Colors.white),
            ),
          ),
      ],
    );
  }

  static String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first.characters.take(2).toString().toUpperCase();
    return (parts.first.characters.first + parts.last.characters.first).toUpperCase();
  }
}

/// The XCALL wordmark + phone-wave mark, drawn in code (no copied assets).
class XLogo extends StatelessWidget {
  const XLogo({super.key, this.size = 40, this.showWordmark = true});
  final double size;
  final bool showWordmark;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: XColors.emerald,
            borderRadius: BorderRadius.circular(size * 0.28),
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Icon(Icons.phone, size: size * 0.5, color: Colors.white),
              Positioned(
                right: size * 0.12,
                top: size * 0.14,
                child: Container(
                  width: size * 0.16,
                  height: size * 0.16,
                  decoration: const BoxDecoration(
                      color: Colors.white, shape: BoxShape.circle),
                ),
              ),
            ],
          ),
        ),
        if (showWordmark) ...[
          const SizedBox(width: 10),
          Text(
            'XCALL',
            style: TextStyle(
              fontSize: size * 0.55,
              fontWeight: FontWeight.w900,
              letterSpacing: 2.5,
            ),
          ),
        ],
      ],
    );
  }
}

/// Animated dialpad key: scales down on press + haptic tick.
class DialKey extends StatefulWidget {
  const DialKey({
    super.key,
    required this.label,
    this.sub,
    required this.onTap,
    this.onLongPress,
    this.big = false,
  });
  final String label;
  final String? sub;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool big;

  @override
  State<DialKey> createState() => _DialKeyState();
}

class _DialKeyState extends State<DialKey> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 90));
  late final Animation<double> _scale =
      Tween<double>(begin: 1.0, end: 0.88).animate(_c);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return GestureDetector(
      onTapDown: (_) {
        _c.forward();
        HapticFeedback.selectionClick();
      },
      onTapUp: (_) => _c.reverse(),
      onTapCancel: () => _c.reverse(),
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      child: ScaleTransition(
        scale: _scale,
        child: Container(
          width: widget.big ? 84 : 72,
          height: widget.big ? 84 : 72,
          decoration: BoxDecoration(
            color: dark ? XColors.darkSurface : Colors.white,
            shape: BoxShape.circle,
            border: Border.all(
                color: dark ? XColors.darkBorder : XColors.lightBorder),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: dark ? 0.35 : 0.06),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(widget.label,
                  style: TextStyle(
                      fontSize: widget.big ? 32 : 28,
                      fontWeight: FontWeight.w600,
                      height: 1.0)),
              if (widget.sub != null)
                Text(widget.sub!,
                    style: TextStyle(
                        fontSize: 11,
                        color: Theme.of(context)
                            .textTheme
                            .bodySmall
                            ?.color
                            ?.withValues(alpha: 0.55),
                        letterSpacing: 2,
                        height: 1.2)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Expanding ringing pulse rings for the incoming-call screen.
class RingPulse extends StatefulWidget {
  const RingPulse({super.key, required this.child, this.color = XColors.emerald});
  final Widget child;
  final Color color;

  @override
  State<RingPulse> createState() => _RingPulseState();
}

class _RingPulseState extends State<RingPulse> with TickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1800))
        ..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, child) {
        return Stack(
          alignment: Alignment.center,
          children: [
            for (int i = 0; i < 3; i++)
              _Ring(
                progress: ((_c.value + i / 3) % 1.0),
                color: widget.color,
              ),
            child!,
          ],
        );
      },
      child: widget.child,
    );
  }
}

class _Ring extends StatelessWidget {
  const _Ring({required this.progress, required this.color});
  final double progress;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final size = 150 + progress * 130;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
            color: color.withValues(alpha: (1 - progress) * 0.5), width: 2),
      ),
    );
  }
}

/// Slide-to-answer: drag the green thumb to the right to answer.
class SlideToAnswer extends StatefulWidget {
  const SlideToAnswer({super.key, required this.onAnswered});
  final VoidCallback onAnswered;

  @override
  State<SlideToAnswer> createState() => _SlideToAnswerState();
}

class _SlideToAnswerState extends State<SlideToAnswer> {
  double _dx = 0;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final maxDx = width - 72;
        return Container(
          height: 64,
          decoration: BoxDecoration(
            color: XColors.emerald.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(32),
            border: Border.all(color: XColors.emerald.withValues(alpha: 0.4)),
          ),
          child: Stack(
            alignment: Alignment.centerLeft,
            children: [
              Center(
                child: Text(
                  'Slide to answer',
                  style: TextStyle(
                    color: XColors.emerald,
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                    letterSpacing: 0.3,
                  ),
                ),
              ),
              Positioned(
                left: 4 + _dx,
                child: GestureDetector(
                  onHorizontalDragUpdate: (d) {
                    setState(() {
                      _dx = (_dx + d.delta.dx).clamp(0, maxDx);
                    });
                  },
                  onHorizontalDragEnd: (_) {
                    if (_dx >= maxDx * 0.85) {
                      HapticFeedback.mediumImpact();
                      widget.onAnswered();
                    }
                    setState(() => _dx = 0);
                  },
                  child: Container(
                    width: 56,
                    height: 56,
                    decoration: const BoxDecoration(
                      color: XColors.emerald,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.phone, color: Colors.white),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Small status dot: green = registered, amber = registering, red = failed.
class StatusDot extends StatelessWidget {
  const StatusDot({super.key, required this.color, this.size = 10});
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(color: color.withValues(alpha: 0.5), blurRadius: 6),
        ],
      ),
    );
  }
}

/// Helper: format seconds as mm:ss.
String fmtDuration(int seconds) {
  final m = seconds ~/ 60;
  final s = seconds % 60;
  return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
}

String fmtTimeAgo(DateTime t) {
  final diff = DateTime.now().difference(t);
  if (diff.inMinutes < 1) return 'Just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
  if (diff.inHours < 24) return '${diff.inHours}h ago';
  if (diff.inDays < 7) return '${diff.inDays}d ago';
  return '${t.day}/${t.month}/${t.year}';
}

/// Spinning "thinking" dots for the calling state.
class TypingDots extends StatefulWidget {
  const TypingDots({super.key});
  @override
  State<TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<TypingDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 900))
        ..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: List.generate(3, (i) {
            final phase = ((_c.value * 3 + i) % 3) / 3;
            final scale = 0.6 + 0.4 * math.sin(phase * math.pi);
            return Container(
              margin: const EdgeInsets.symmetric(horizontal: 3),
              width: 8 * scale + 3,
              height: 8 * scale + 3,
              decoration: const BoxDecoration(
                  color: XColors.emerald, shape: BoxShape.circle),
            );
          }),
        );
      },
    );
  }
}
