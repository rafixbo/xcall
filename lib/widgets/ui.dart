import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models.dart';

/// XCALL design system — v1.1 premium pass.
///
/// Direction: a high-end dialer (iPhone Phone-like), NOT a cheap neon app.
/// Deep charcoal surfaces with depth from LAYERING + soft shadow + thin
/// 1px borders — never pure black, never garish gradients, never neon glow.
/// One refined accent: deep muted emerald. Warm neutral text. Generous
/// spacing, 20–28px radii, small-caps section labels, light-weight display
/// numbers. Motion: springs + 250–350ms easeOutCubic everywhere.
class XColors {
  // Muted deep emerald — the single accent. Never neon.
  static const emerald = Color(0xFF0EA47C);
  static const emeraldDark = Color(0xFF0B7A5F);
  static const emeraldSoft = Color(0xFF14B58A);
  static const danger = Color(0xFFE5484D);
  static const dangerDark = Color(0xFFC93A3F);
  static const amber = Color(0xFFE5A13C);
  // Dark: layered charcoal, not pure black.
  static const darkBg = Color(0xFF0F141A);
  static const darkSurface = Color(0xFF161D26);
  static const darkCard = Color(0xFF1C2530);
  static const darkRaised = Color(0xFF232F3D);
  static const darkBorder = Color(0xFF2A3646);
  static const darkText = Color(0xFFF2F5F7);
  static const darkTextSecondary = Color(0xFF9AA7B4);
  static const darkTextFaint = Color(0xFF6B7A88);
  // Light: soft grey background, white cards.
  static const lightBg = Color(0xFFF1F4F6);
  static const lightSurface = Colors.white;
  static const lightBorder = Color(0xFFE3E9EE);
  static const lightText = Color(0xFF10181F);
  static const lightTextSecondary = Color(0xFF5B6B78);
}

ThemeData xcallTheme(bool dark) {
  final bg = dark ? XColors.darkBg : XColors.lightBg;
  final surface = dark ? XColors.darkSurface : XColors.lightSurface;
  final card = dark ? XColors.darkCard : Colors.white;
  final border = dark ? XColors.darkBorder : XColors.lightBorder;
  final text = dark ? XColors.darkText : XColors.lightText;
  final textSecondary = dark ? XColors.darkTextSecondary : XColors.lightTextSecondary;

  final scheme = ColorScheme(
    brightness: dark ? Brightness.dark : Brightness.light,
    primary: XColors.emerald,
    onPrimary: Colors.white,
    secondary: XColors.emerald,
    onSecondary: Colors.white,
    error: XColors.danger,
    onError: Colors.white,
    surface: surface,
    onSurface: text,
    surfaceContainerHighest: card,
    outline: border,
  );

  const pageTransition = _FadeSlideTransitionsBuilder();
  final base = ThemeData(
    useMaterial3: true,
    brightness: dark ? Brightness.dark : Brightness.light,
    colorScheme: scheme,
    scaffoldBackgroundColor: bg,
    cardColor: card,
    dividerColor: border,
    hintColor: textSecondary,
    appBarTheme: AppBarTheme(
      backgroundColor: bg,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        color: text,
        fontSize: 24,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.3,
      ),
      iconTheme: IconThemeData(color: text),
    ),
    textTheme: TextTheme(
      displayLarge: TextStyle(
          color: text, fontSize: 40, fontWeight: FontWeight.w300, letterSpacing: -0.5),
      displayMedium: TextStyle(
          color: text, fontSize: 30, fontWeight: FontWeight.w600, letterSpacing: -0.3),
      titleLarge: TextStyle(
          color: text, fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: -0.2),
      titleMedium: TextStyle(
          color: text, fontSize: 16, fontWeight: FontWeight.w600),
      titleSmall: TextStyle(
          color: text, fontSize: 14, fontWeight: FontWeight.w600),
      bodyLarge: TextStyle(color: text, fontSize: 15, height: 1.45),
      bodyMedium: TextStyle(color: text, fontSize: 14, height: 1.45),
      bodySmall: TextStyle(color: textSecondary, fontSize: 12.5, height: 1.4),
      labelSmall: TextStyle(
          color: textSecondary,
          fontSize: 11,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.4),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: surface,
      elevation: 0,
      indicatorColor: XColors.emerald.withValues(alpha: 0.16),
      indicatorShape:
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      labelTextStyle: WidgetStateProperty.resolveWith((states) => TextStyle(
            fontSize: 11,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w700
                : FontWeight.w500,
            color: states.contains(WidgetState.selected)
                ? XColors.emerald
                : textSecondary,
          )),
      iconTheme: WidgetStateProperty.resolveWith((states) => IconThemeData(
            color: states.contains(WidgetState.selected)
                ? XColors.emerald
                : textSecondary,
            size: 24,
          )),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: surface,
      indicatorColor: XColors.emerald.withValues(alpha: 0.14),
      indicatorShape:
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      selectedIconTheme: const IconThemeData(color: XColors.emerald, size: 24),
      unselectedIconTheme: IconThemeData(color: textSecondary, size: 24),
      selectedLabelTextStyle: const TextStyle(
          color: XColors.emerald, fontSize: 11, fontWeight: FontWeight.w700),
      unselectedLabelTextStyle: TextStyle(
          color: textSecondary, fontSize: 11, fontWeight: FontWeight.w500),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.all(Colors.white),
      trackColor: WidgetStateProperty.resolveWith((states) =>
          states.contains(WidgetState.selected)
              ? XColors.emerald
              : border),
      trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: XColors.emerald, width: 1.5),
      ),
      labelStyle: TextStyle(color: textSecondary),
      hintStyle: TextStyle(color: textSecondary),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: XColors.emerald,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: text,
        side: BorderSide(color: border),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      titleTextStyle: TextStyle(
          color: text, fontSize: 18, fontWeight: FontWeight.w700),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: dark ? XColors.darkRaised : const Color(0xFF1C2530),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    listTileTheme: ListTileThemeData(
      iconColor: textSecondary,
      titleTextStyle: TextStyle(
          color: text, fontSize: 15, fontWeight: FontWeight.w600),
      subtitleTextStyle: TextStyle(color: textSecondary, fontSize: 13),
      // Zero padding used to leave list avatars/text flush against the
      // screen edges. Tiles that need edge-to-edge layout set their own
      // contentPadding explicitly.
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: pageTransition,
      TargetPlatform.iOS: pageTransition,
      TargetPlatform.windows: pageTransition,
      TargetPlatform.macOS: pageTransition,
      TargetPlatform.linux: pageTransition,
    }),
  );
  return base;
}

/// Fade + slight rise on every route push — no default Material jump.
class _FadeSlideTransitionsBuilder extends PageTransitionsBuilder {
  const _FadeSlideTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final curved =
        CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 0.02),
          end: Offset.zero,
        ).animate(curved),
        child: child,
      ),
    );
  }
}

/// Layered card: card colour + 1px border + soft shadow. The core surface
/// of the whole redesign.
class XCard extends StatelessWidget {
  const XCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.onTap,
    this.radius = 24,
  });
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final card = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: Theme.of(context).dividerColor.withValues(alpha: 0.7),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? 0.28 : 0.05),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: child,
    );
    if (onTap == null) return card;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(radius),
        child: card,
      ),
    );
  }
}

/// Small-caps section label — the section headers across Settings etc.
class XSectionLabel extends StatelessWidget {
  const XSectionLabel(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 24, bottom: 8, left: 4),
      child: Text(
        text.toUpperCase(),
        style: Theme.of(context).textTheme.labelSmall,
      ),
    );
  }
}

/// Soft status pill: coloured dot + label on a tinted background.
/// Registered = soft green pill, never a bare coloured dot.
class XStatusPill extends StatelessWidget {
  const XStatusPill({super.key, required this.state});
  final RegState state;

  @override
  Widget build(BuildContext context) {
    final color = switch (state) {
      RegState.registered => XColors.emerald,
      RegState.registering => XColors.amber,
      RegState.failed => XColors.danger,
      RegState.standby => XColors.darkTextSecondary,
      _ => XColors.darkTextSecondary,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            state.label,
            style: TextStyle(
              color: color,
              fontWeight: FontWeight.w700,
              fontSize: 11.5,
            ),
          ),
        ],
      ),
    );
  }
}

/// Spring press wrapper: scales to 0.94 on press, springs back with
/// easeOutBack on release, plus a light haptic tick.
class XPressable extends StatefulWidget {
  const XPressable({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
  });
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  State<XPressable> createState() => _XPressableState();
}

class _XPressableState extends State<XPressable>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
  );
  late final Animation<double> _scale = Tween<double>(begin: 1.0, end: 0.94)
      .animate(CurvedAnimation(parent: _c, curve: Curves.easeOutCubic));

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _pressDown() {
    _c.animateTo(1.0,
        duration: const Duration(milliseconds: 100),
        curve: Curves.easeOutCubic);
    HapticFeedback.selectionClick();
  }

  void _release() {
    _c.animateTo(0.0,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutBack);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => _pressDown(),
      onTapUp: (_) => _release(),
      onTapCancel: () => _release(),
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      child: ScaleTransition(scale: _scale, child: widget.child),
    );
  }
}

/// Staggered list entrance: fades + rises in, delayed by index. Used for
/// Recents / Contacts / Messages rows so lists feel alive, not popped-in.
class Stagger extends StatefulWidget {
  const Stagger({super.key, required this.index, required this.child});
  final int index;
  final Widget child;

  @override
  State<Stagger> createState() => _StaggerState();
}

class _StaggerState extends State<Stagger>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 350),
  );
  late final Animation<double> _opacity = CurvedAnimation(
    parent: _c,
    curve: Curves.easeOutCubic,
  );
  late final Animation<Offset> _slide = Tween<Offset>(
    begin: const Offset(0, 0.12),
    end: Offset.zero,
  ).animate(CurvedAnimation(parent: _c, curve: Curves.easeOutCubic));

  @override
  void initState() {
    super.initState();
    // Cap the stagger: item 15 used to stay invisible for ~675 ms.
    Future<void>.delayed(
        Duration(milliseconds: (widget.index > 8 ? 8 : widget.index) * 45),
        () {
      if (mounted) _c.forward();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _opacity,
      child: SlideTransition(position: _slide, child: widget.child),
    );
  }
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
            color: XColors.emerald.withValues(alpha: 0.12),
            shape: BoxShape.circle,
            border: Border.all(
                color: XColors.emerald.withValues(alpha: 0.32), width: 1.5),
          ),
          alignment: Alignment.center,
          child: Text(
            initials,
            style: TextStyle(
              color: XColors.emerald,
              fontWeight: FontWeight.w700,
              fontSize: size * 0.34,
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
            borderRadius: BorderRadius.circular(size * 0.3),
            boxShadow: [
              BoxShadow(
                color: XColors.emerald.withValues(alpha: 0.35),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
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
              fontSize: size * 0.52,
              fontWeight: FontWeight.w800,
              letterSpacing: 2.2,
            ),
          ),
        ],
      ],
    );
  }
}

/// Animated dialpad key: spring press (scale down, easeOutBack return) +
/// haptic tick. Light-weight large digit, small tracked letters.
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
      AnimationController(vsync: this, duration: const Duration(milliseconds: 380));
  late final Animation<double> _scale = Tween<double>(begin: 1.0, end: 0.92)
      .animate(CurvedAnimation(parent: _c, curve: Curves.easeOutCubic));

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
        _c.animateTo(1.0,
            duration: const Duration(milliseconds: 100),
            curve: Curves.easeOutCubic);
        HapticFeedback.selectionClick();
      },
      onTapUp: (_) => _c.animateTo(0.0,
          duration: const Duration(milliseconds: 380),
          curve: Curves.easeOutBack),
      onTapCancel: () => _c.animateTo(0.0,
          duration: const Duration(milliseconds: 380),
          curve: Curves.easeOutBack),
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
                color: Colors.black.withValues(alpha: dark ? 0.3 : 0.05),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(widget.label,
                  style: TextStyle(
                      fontSize: widget.big ? 32 : 30,
                      fontWeight: FontWeight.w300,
                      height: 1.0)),
              if (widget.sub != null)
                Text(widget.sub!,
                    style: TextStyle(
                        fontSize: 10,
                        color: Theme.of(context)
                            .textTheme
                            .bodySmall
                            ?.color,
                        letterSpacing: 2.5,
                        height: 1.4)),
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
      AnimationController(vsync: this, duration: const Duration(milliseconds: 2000))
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
            color: color.withValues(alpha: (1 - progress) * 0.35), width: 1.5),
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
        // Guard: a track narrower than the 72 px knob used to make
        // clamp(0, negative) throw.
        final maxDx = width - 72 > 0 ? width - 72 : 0.0;
        return Container(
          height: 64,
          decoration: BoxDecoration(
            color: XColors.emerald.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(32),
            border: Border.all(color: XColors.emerald.withValues(alpha: 0.35)),
          ),
          child: Stack(
            alignment: Alignment.centerLeft,
            children: [
              const Center(
                child: Text(
                  'Slide to answer',
                  style: TextStyle(
                    color: XColors.emerald,
                    fontWeight: FontWeight.w600,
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
                    decoration: BoxDecoration(
                      color: XColors.emerald,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: XColors.emerald.withValues(alpha: 0.4),
                          blurRadius: 12,
                          offset: const Offset(0, 3),
                        ),
                      ],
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

/// Small status dot (kept for compact spots like the account picker).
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
          BoxShadow(color: color.withValues(alpha: 0.4), blurRadius: 6),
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
