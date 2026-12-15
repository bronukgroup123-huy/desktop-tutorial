import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_client/core/app_theme.dart';
import 'package:flutter_client/data/download_bonus.dart';
import 'package:flutter_client/features/friends/referral.dart';
import 'package:flutter_client/features/navigation/nav_bar_style.dart';

class MainNavigationScreen extends ConsumerStatefulWidget {
  final StatefulNavigationShell navigationShell;

  const MainNavigationScreen({super.key, required this.navigationShell});

  @override
  ConsumerState<MainNavigationScreen> createState() => _MainNavigationScreenState();
}

class _MainNavigationScreenState extends ConsumerState<MainNavigationScreen> {
  StatefulNavigationShell get navigationShell => widget.navigationShell;

  @override
  void initState() {
    super.initState();
    // Встановили за посиланням друга — один раз передати код запрошення (B9.5).
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final label = await redeemInstallReferral(ref);
      if (label != null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(key: const ValueKey('referral-snack'), content: Text(label), duration: const Duration(seconds: 6)),
        );
      }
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
    // «+10 спор за офлайн карту» — після будь-якого завантаження для офлайну (PO 2026-12-06).
    ref.listen<String?>(downloadBonusProvider, (_, label) {
      if (label == null) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(key: const ValueKey('download-bonus-snack'), content: Text(label), duration: const Duration(seconds: 4)),
      );
      ref.read(downloadBonusProvider.notifier).shown();
    });
    const profileIndex = 4;
    final pages = ref.watch(profileStackObserverProvider);
    return ListenableBuilder(
      listenable: Listenable.merge([pages.depth, pages.seeThrough]),
      builder: (context, child) {
        final profile = navigationShell.currentIndex == profileIndex;
        // хатинка просвічує крізь панель на самій вкладці «Профіль» і в кімнатах хатинки (магазин, «Спори»);
        // на інших екранах, відкритих у ній, сторінка закінчується над панеллю, а під панеллю — колір колод
        return Scaffold(
          extendBody: profile && (pages.depth.value <= 1 || pages.seeThrough.value),
          backgroundColor: profile ? kProfileNavUnderlay : null,
          body: navigationShell,
          bottomNavigationBar: child,
        );
      },
      child: Container(
        key: const ValueKey('main-nav-bar'),
        height: 72 + MediaQuery.of(context).padding.bottom,
        decoration: navBarDecoration(profile: navigationShell.currentIndex == profileIndex),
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
    );
  }
}

class _TabItem {
  final String id;
  final String label;
  final String iconAsset;

  const _TabItem({required this.id, required this.label, required this.iconAsset});
}

/// Матриця відтінків сірого (luminance) для неактивних іконок.
const List<double> _grayscale = [
  0.2126, 0.7152, 0.0722, 0, 0,
  0.2126, 0.7152, 0.0722, 0, 0,
  0.2126, 0.7152, 0.0722, 0, 0,
  0, 0, 0, 1, 0,
];

class _TabButton extends StatelessWidget {
  final _TabItem tab;
  final bool isActive;

  /// У «Профілі»: більші непрозорі значки, кремові підписи (PO 2026-12-14).
  final bool profile;
  final VoidCallback onTap;

  const _TabButton({required this.tab, required this.isActive, required this.profile, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: profile ? 4 : 8, horizontal: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (profile)
                // непрозорі; неактивні трохи приглушені, активна — у повному кольорі
                SvgPicture.asset(
                  tab.iconAsset,
                  key: ValueKey('nav-icon-${tab.id}'),
                  width: kProfileNavIcon,
                  height: kProfileNavIcon,
                  colorFilter: isActive ? null : ColorFilter.matrix(saturationMatrix(kProfileNavIdleSaturation)),
                )
              else
                // Flat-іконки кольорові: активна — у повному кольорі, неактивні — приглушені.
                Opacity(
                  opacity: isActive ? 1 : 0.55,
                  child: SvgPicture.asset(
                    tab.iconAsset,
                    key: ValueKey('nav-icon-${tab.id}'),
                    width: 36,
                    height: 36,
                    colorFilter: isActive ? null : const ColorFilter.matrix(_grayscale),
                  ),
                ),
              SizedBox(height: profile ? 2 : 3),
              Text(
                tab.label,
                style: profile
                    ? TextStyle(
                        fontSize: 11,
                        fontWeight: isActive ? FontWeight.w700 : FontWeight.w600,
                        color: isActive ? kProfileNavLabelActive : kProfileNavLabel,
                        shadows: const [Shadow(color: Color(0xCC24120A), offset: Offset(0, 1))],
                      )
                    : TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: isActive ? AppTheme.orange : AppTheme.textMuted,
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}