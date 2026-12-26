import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_client/core/app_theme.dart';
import 'package:flutter_client/data/download_bonus.dart';
import 'package:flutter_client/features/friends/referral.dart';
import 'package:flutter_client/features/navigation/nav_bar_style.dart';
import 'package:flutter_client/features/navigation/permissions_intro.dart';
import 'package:flutter_client/features/navigation/push_sync.dart';
import 'package:flutter_client/features/navigation/room_art_warmup.dart';
import 'package:flutter_client/features/profile/trophy_cabinet.dart' show cabinetFor, profileBgAsset;
import 'package:flutter_client/features/map/map_wallpaper.dart' show mapWallpaperAsset, mapWallpaperSupported;
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/core/perf_lab.dart';

class MainNavigationScreen extends ConsumerStatefulWidget {
  final StatefulNavigationShell navigationShell;

  const MainNavigationScreen({super.key, required this.navigationShell});

  @override
  ConsumerState<MainNavigationScreen> createState() => _MainNavigationScreenState();
}

class _MainNavigationScreenState extends ConsumerState<MainNavigationScreen> {
  StatefulNavigationShell get navigationShell => widget.navigationShell;

  /// Великі картини головних вкладок: шпалера карти (лише Android) і вибрані в магазині фон профілю та шафа трофеїв.
  List<String?> _mainTabArt() {
    final equipped = ref.read(meProvider).valueOrNull?.equipped ?? const <String, String>{};
    final shelf = cabinetFor(equipped['trophy_shelf']);
    return [
      if (mapWallpaperSupported) mapWallpaperAsset,
      profileBgAsset(equipped['profile_bg']),
      shelf.wall,
      shelf.bay,
      shelf.frame,
    ];
  }

  @override
  void initState() {
    super.initState();
    // Картини кімнат — у кеш заздалегідь, щоб вкладки відкривались одразу, без порожніх кадрів (PO 2026-12-20).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(warmRoomArt(context, first: _mainTabArt()));
    });
    // Встановили за посиланням друга — один раз передати код запрошення (B9.5).
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final label = await redeemInstallReferral(ref);
      if (label != null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(key: const ValueKey('referral-snack'), content: Text(label), duration: const Duration(seconds: 6)),
        );
      }
      // одразу після першого входу — сповіщення й місцезнаходження з поясненням (PO 2026-12-19)
      if (mounted) await maybeAskPermissions(context, ref);
    });
  }

  static const List<_TabItem> _tabs = [
    _TabItem(id: 'forecast', label: 'Прогноз', iconAsset: 'assets/icons/ic_forecast.svg'),
    _TabItem(id: 'map', label: 'Карта', iconAsset: 'assets/icons/ic_map.svg'),
    _TabItem(id: 'recognize', label: 'Розпізнати', iconAsset: 'assets/icons/ic_recognize.svg'),
    _TabItem(id: 'safety', label: 'Безпека', iconAsset: 'assets/icons/ic_safety.svg'),
    _TabItem(id: 'profile', label: 'Профіль', iconAsset: 'assets/icons/ic_profile.svg'),
  ];

  @override
  Widget build(BuildContext context) {
    ref.watch(pushSyncProvider);
    // Кімнати профілю (друзі, крамниця, навчання, спори) — у кеш, коли «Профіль» відкрили вперше.
    if (widget.navigationShell.currentIndex == kTabProfile) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(warmProfileRooms(context));
      });
    }
    // «+10 спор за офлайн карту» — після будь-якого завантаження для офлайну (PO 2026-12-06).
    ref.listen<String?>(downloadBonusProvider, (_, label) {
      if (label == null) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(key: const ValueKey('download-bonus-snack'), content: Text(label), duration: const Duration(seconds: 4)),
      );
      ref.read(downloadBonusProvider.notifier).shown();
    });
    const profileIndex = kTabProfile;
    final profile = navigationShell.currentIndex == profileIndex;
    final recognize = navigationShell.currentIndex == kTabRecognize;
    final safety = navigationShell.currentIndex == kTabSafety;
    final forecast = navigationShell.currentIndex == kTabForecast;
    final mq = MediaQuery.of(context);
    final bar = 72 + mq.padding.bottom;
    // Тіло завжди під панеллю (extendBody не перемикається): інакше при кожному переході у «Профіль» і назад
    // змінювався відступ знизу для ВСІХ вкладок одразу — і всі п'ять (з картою) перебудовувались і
    // перемальовувались (PERF, PO 2026-12-15). Відступ під панель тепер дає кожна вкладка сама ([tabBranches]).
    return Scaffold(
      extendBody: true,
      backgroundColor: profile ? kProfileNavUnderlay : null,
      body: _NavInsets(bar: bar, keyboard: mq.viewInsets.bottom, child: navigationShell),
      // ClipRect і BackdropFilter — завжди в дереві (вмикається лише розмиття), щоб панель не перебудовувалась.
      bottomNavigationBar: ClipRect(
        child: PerfLabBuilder(builder: (context, lab) => BackdropFilter(
          key: const ValueKey('main-nav-frost'),
          // «Розпізнати»: прозора мутно-зелена — мох розмито просвічує крізь панель (PO 2026-12-20);
          // «Безпека» — так само, у темно-зеленому кольорі вкладки (PO 2026-12-21)
          // «Прогноз» — у коричнево-зеленому кольорі лісової підстилки (UI-048, PO 2026-12-22)
          enabled: (recognize || safety || forecast) && lab.navBlur,
          filter: ImageFilter.blur(sigmaX: kRecognizeNavBlur, sigmaY: kRecognizeNavBlur),
          child: Container(
        key: const ValueKey('main-nav-bar'),
        height: 72 + MediaQuery.of(context).padding.bottom,
        decoration: recognize
            ? kRecognizeNavDecoration
            : safety
                ? kSafetyNavDecoration
                : forecast
                    ? kForecastNavDecoration
                    : navBarDecoration(profile: profile),
        child: SafeArea(
          top: false,
          child: Row(
            children: _tabs.asMap().entries.map((entry) {
              final index = entry.key;
              final tab = entry.value;
              final isActive = navigationShell.currentIndex == index;
              return Expanded(
                child: _TabButton(
                  tab: tab,
                  isActive: isActive,
                  profile: navigationShell.currentIndex == profileIndex,
                  frosted: recognize || safety || forecast,
                  onTap: () => navigationShell.goBranch(
                    index,
                    initialLocation: index == navigationShell.currentIndex,
                  ),
                ),
              );
            }).toList(),
          ),
        ),
      ),
        )),
      ),
    );
  }
}

/// Номер вкладки «Профіль».
const kTabProfile = 4;

/// Номер вкладки «Розпізнати».
const kTabRecognize = 2;

/// Номер вкладки «Прогноз».
const kTabForecast = 0;

/// Номер вкладки «Безпека».
const kTabSafety = 3;

/// Висота навігаційної панелі й клавіатури — для відступів вкладок під панель.
class _NavInsets extends InheritedWidget {
  const _NavInsets({required this.bar, required this.keyboard, required super.child});

  final double bar;
  final double keyboard;

  @override
  bool updateShouldNotify(_NavInsets old) => old.bar != bar || old.keyboard != keyboard;
}

/// Вкладки одна над одною (як `StatefulShellRoute.indexedStack`), кожна зі своїм відступом під панель:
/// - звичайні вкладки й екрани, відкриті в «Профілі», закінчуються над панеллю;
/// - сама вкладка «Профіль» і кімнати хатинки (магазин, «Спори») — під панеллю, хатинка просвічує крізь неї.
/// Перехід між вкладками змінює лише номер видимої — розміри й відступи інших вкладок не змінюються,
/// тож вони не перебудовуються (PERF, PO 2026-12-15).
Widget tabBranches(BuildContext context, StatefulNavigationShell shell, List<Widget> children) =>
    _TabBranches(currentIndex: shell.currentIndex, children: children);

/// Перетікання між вкладками (PO 2026-12-20: «більш плавним і швидким»): 150 мс.
const kTabFade = Duration(milliseconds: 150);

class _TabBranches extends ConsumerStatefulWidget {
  const _TabBranches({required this.currentIndex, required this.children});

  final int currentIndex;
  final List<Widget> children;

  @override
  ConsumerState<_TabBranches> createState() => _TabBranchesState();
}

/// Нова вкладка з'являється одразу — знизу, вже з дотиками; попередня лежить згори й розчиняється
/// (PO 2026-12-20: «довго відкривається», «блимає білий фон»). Розчинятися вона починає лише після того,
/// як нова вкладка намалювала свій перший кадр, — тож крізь стару ніколи не видно порожнього екрана.
/// Після переходу — знову одна видима вкладка, інші поза екраном і не малюються.
class _TabBranchesState extends ConsumerState<_TabBranches> with SingleTickerProviderStateMixin {
  late final _fade = AnimationController(vsync: this, duration: kTabFade, value: 1);
  int? _previous;

  @override
  void didUpdateWidget(_TabBranches old) {
    super.didUpdateWidget(old);
    if (old.currentIndex == widget.currentIndex) return;
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _previous = null;
      _fade.value = 1;
      return;
    }
    // попередня — повністю видима, поки нова вкладка малює перший кадр під нею
    _previous = old.currentIndex;
    _fade.value = 0;
    final target = widget.currentIndex;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget.currentIndex != target) return;
      _fade.forward(from: 0).whenCompleteOrCancel(() {
        if (mounted && widget.currentIndex == target) setState(() => _previous = null);
      });
    });
  }

  @override
  void dispose() {
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pages = ref.watch(profileStackObserverProvider);
    final recognizePages = ref.watch(recognizeStackObserverProvider);
    final safetyPages = ref.watch(safetyStackObserverProvider);
    final forecastPages = ref.watch(forecastStackObserverProvider);
    final current = widget.currentIndex;
    final previous = _previous;
    final fadeOut = ReverseAnimation(CurvedAnimation(parent: _fade, curve: Curves.easeOut));
    Widget tab(int i, Widget child) => Offstage(
          // ключ — щоб вкладка зберігала стан, коли попередня переїжджає нагору стосу
          key: ValueKey(i),
          offstage: i != current && i != previous,
          child: TickerMode(
            enabled: i == current,
            child: IgnorePointer(
              ignoring: i != current,
              // обгортка завжди та сама (змінюється лише анімація) — дерево вкладки не перебудовується
              child: FadeTransition(
                opacity: i == previous ? fadeOut : kAlwaysCompleteAnimation,
                child: i == kTabProfile
                    ? ListenableBuilder(
                        listenable: Listenable.merge([pages.depth, pages.seeThrough]),
                        builder: (context, child) =>
                            _TabInset(under: pages.depth.value <= 1 || pages.seeThrough.value, child: child!),
                        child: child,
                      )
                    : i == kTabRecognize || i == kTabSafety || i == kTabForecast
                        // мох / мапа / лісова підстилка — під панеллю лише на самій вкладці; відкриті в ній
                        // екрани — над панеллю
                        ? ValueListenableBuilder<int>(
                            valueListenable: (i == kTabRecognize
                                    ? recognizePages
                                    : i == kTabSafety
                                        ? safetyPages
                                        : forecastPages)
                                .depth,
                            builder: (context, depth, child) => _TabInset(under: depth <= 1, child: child!),
                            child: child,
                          )
                        : _TabInset(under: false, child: child),
              ),
            ),
          ),
        );
    return Stack(
      fit: StackFit.passthrough,
      children: [
        for (final (i, child) in widget.children.indexed)
          if (i != previous) tab(i, child),
        // попередня — згори, розчиняється
        if (previous != null) tab(previous, widget.children[previous]),
      ],
    );
  }
}

class _TabInset extends StatelessWidget {
  const _TabInset({required this.under, required this.child});

  /// Вміст іде під панель (панель прозора над хатинкою).
  final bool under;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    // однакове дерево в обох станах — інакше вкладка (з її навігатором) створювалась би наново
    final nav = context.dependOnInheritedWidgetOfExactType<_NavInsets>();
    final mq = MediaQuery.of(context);
    // з клавіатурою тіло й так закінчується над нею (а панель — під нею)
    final pad = under || nav == null ? 0.0 : (nav.bar - nav.keyboard).clamp(0.0, nav.bar);
    return Padding(
      padding: EdgeInsets.only(bottom: pad),
      child: MediaQuery(data: under ? mq : mq.removePadding(removeBottom: true), child: child),
    );
  }
}

class _TabItem {
  final String id;
  final String label;
  final String iconAsset;

  const _TabItem({required this.id, required this.label, required this.iconAsset});
}

class _TabButton extends StatelessWidget {
  final _TabItem tab;
  final bool isActive;

  /// У «Профілі»: кремові підписи на дерев'яній панелі (PO 2026-12-14).
  final bool profile;

  /// У «Розпізнати» й «Безпеці»: світлі підписи на розмитій зеленій панелі (значки без змін).
  final bool frosted;
  final VoidCallback onTap;

  const _TabButton({required this.tab, required this.isActive, required this.profile, this.frosted = false, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              // На всіх вкладках однаково (PO 2026-12-22): більші непрозорі значки,
              // неактивні трохи приглушені, активна — у повному кольорі.
              SvgPicture.asset(
                tab.iconAsset,
                key: ValueKey('nav-icon-${tab.id}'),
                width: kProfileNavIcon,
                height: kProfileNavIcon,
                colorFilter: isActive ? null : ColorFilter.matrix(saturationMatrix(kProfileNavIdleSaturation)),
              ),
              const SizedBox(height: 2),
              // один рядок: з великим шрифтом підпис зменшується, а не переноситься й не випирає з панелі
              // (висота панелі фіксована — шрифт підпису росте щонайбільше в 1,2 раза)
              MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.2,
                child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                tab.label,
                maxLines: 1,
                style: profile
                    ? TextStyle(
                        fontSize: 11,
                        fontWeight: isActive ? FontWeight.w700 : FontWeight.w600,
                        color: isActive ? kProfileNavLabelActive : kProfileNavLabel,
                        shadows: const [Shadow(color: Color(0xCC24120A), offset: Offset(0, 1))],
                      )
                    : frosted
                        ? TextStyle(
                            fontSize: 11,
                            fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
                            color: isActive ? kProfileNavLabelActive : kRecognizeNavLabel,
                            shadows: const [Shadow(color: Color(0xCC14220B), offset: Offset(0, 1))],
                          )
                        : TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                            color: isActive ? AppTheme.orange : AppTheme.textMuted,
                          ),
              ),
              ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}