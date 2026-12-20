import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';

/// Перехід між екранами (PO 2026-12-20: «перехід між вкладками зроби більш плавним і швидким»).
/// Новий екран проявляється з легким підйомом за 220 мс (назад — 180 мс) замість стандартних
/// 300–450 мс. «Менше анімації» (система чи налаштування) — без руху, одразу.
class QuickPageTransitionsBuilder extends PageTransitionsBuilder {
  const QuickPageTransitionsBuilder();

  static const forward = Duration(milliseconds: 220);
  static const back = Duration(milliseconds: 180);

  @override
  Duration get transitionDuration => forward;

  @override
  Duration get reverseTransitionDuration => back;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) return child;
    final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween(begin: const Offset(0, 0.025), end: Offset.zero).animate(curved),
        child: child,
      ),
    );
  }
}

/// Переходи застосунку: Android — швидкий ([QuickPageTransitionsBuilder]); iOS — рідний (свайп назад).
final kAppPageTransitions = PageTransitionsTheme(builders: {
  TargetPlatform.android: const QuickPageTransitionsBuilder(),
  TargetPlatform.fuchsia: const QuickPageTransitionsBuilder(),
  TargetPlatform.linux: const QuickPageTransitionsBuilder(),
  TargetPlatform.windows: const QuickPageTransitionsBuilder(),
  TargetPlatform.iOS: const CupertinoPageTransitionsBuilder(),
  TargetPlatform.macOS: const CupertinoPageTransitionsBuilder(),
});
