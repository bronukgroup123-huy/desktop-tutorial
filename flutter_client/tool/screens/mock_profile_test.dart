// Макет нового профілю для PO (не підключений до застосунку), 2026-12-12:
//   - зелену картку прибрано, полиця трофеїв видно повністю;
//   - верхній рядок замість «Профіль» і шестерні: рівень ліворуч, фото профілю трохи лівіше центру,
//     знахідки й бали праворуч; біля фото — маленькі куплені фони в рамках (як у магазині), дотик — поставити;
//   - тло шапки — вибраний фон профілю.
//   FLUTTER_ROOT=… flutter test --update-goldens tool/screens/mock_profile_test.dart
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_client/core/app_theme.dart';
import 'package:flutter_client/core/ui.dart';
import 'package:flutter_client/data/models/me.dart';
import 'package:flutter_client/data/models/trophies.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/features/profile/profile_hero.dart';
import 'package:flutter_client/features/profile/trophy_cabinet.dart';
import 'package:flutter_client/features/profile/user_avatar.dart';
import 'package:flutter_client/features/shop/shop_screen.dart';
import 'package:flutter_client/features/shop/shop_widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../test/profile_test.dart' show FakeMe, registered;

const _weights = ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold', 'Black'];

Future<void> _fonts() async {
  for (final family in ['Inter', 'Merriweather']) {
    final l = FontLoader(family);
    for (final w in _weights) {
      final f = File('assets/fonts/$family-$w.ttf');
      if (f.existsSync()) l.addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
    }
    await l.load();
  }
  final icons = File('${Platform.environment['FLUTTER_ROOT'] ?? ''}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())))).load();
}

/// Куплені фони профілю (у застосунку — з магазину).
const _owned = ['bg_fireflies', 'bg_birch_grove', 'bg_pine_forest', 'bg_autumn'];

class _MockProfile extends ConsumerWidget {
  const _MockProfile({this.topBar = false});

  /// Варіант Б: рівень, знахідки й бали — у верхньому рядку (де були «Профіль» і шестерня), на кремовому тлі.
  final bool topBar;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider).valueOrNull;
    if (me == null) return const SizedBox();
    return Scaffold(
      body: ListView(
        padding: EdgeInsets.zero,
        children: [
          if (topBar) _TopBar(me: me) else _Header(me: me),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              ProfileTrophyCabinet(shelfId: me.equipped['trophy_shelf']),
              const SizedBox(height: 12),
              const ShopTile(),
              const SizedBox(height: 8),
              const AppTile(leading: BrandIcon('map'), title: 'Точки від друзів', subtitle: 'Місця, якими з вами поділилися друзі'),
            ]),
          ),
        ],
      ),
    );
  }
}

/// Варіант В (PO 2026-12-12): закріплена панель. Угорі — велике фото з маленькими фонами, рівень, знахідки, бали
/// й смужка; під час гортання фото відходить, а тло панелі стає напівпрозорим — полиця пропливає під нею, а рівень,
/// знахідки, бали й смужка лишаються чіткими.
class _StickyProfile extends ConsumerWidget {
  const _StickyProfile({this.scroll = 0});

  final double scroll;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider).valueOrNull;
    if (me == null) return const SizedBox();
    final top = MediaQuery.paddingOf(context).top;
    return Scaffold(
      body: CustomScrollView(
        controller: ScrollController(initialScrollOffset: scroll),
        slivers: [
          SliverPersistentHeader(pinned: true, delegate: _StickyHeader(me: me, top: top)),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            sliver: SliverList.list(children: [
              ProfileTrophyCabinet(shelfId: me.equipped['trophy_shelf']),
              const SizedBox(height: 12),
              const ShopTile(),
              const SizedBox(height: 8),
              const AppTile(leading: BrandIcon('map'), title: 'Точки від друзів', subtitle: 'Місця, якими з вами поділилися друзі'),
              const SizedBox(height: 8),
              const AppTile(leading: BrandIcon('learn'), title: 'Навчання', subtitle: 'Тести знань: бали, рівень «Грибознавець», сертифікат'),
              const SizedBox(height: 8),
              const AppTile(leading: BrandIcon('settings'), title: 'Налаштування', subtitle: 'Дані без інтернету, область, акаунт'),
            ]),
          ),
        ],
      ),
    );
  }
}

class _StickyHeader extends SliverPersistentHeaderDelegate {
  _StickyHeader({required this.me, required this.top});

  final Me me;
  final double top;

  static const _row = 196.0, _bar = 36.0, _collapsedRow = 40.0;

  @override
  double get maxExtent => top + _row + _bar;

  @override
  double get minExtent => top + _collapsedRow + _bar;

  @override
  bool shouldRebuild(_StickyHeader old) => old.me != me || old.top != top;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    final t = (shrinkOffset / (maxExtent - minExtent)).clamp(0.0, 1.0);
    final level = me.level;
    final p = heroPalette(level?.id);
    double lerp(double a, double b) => a + (b - a) * t;
    const avatar = 150.0;
    final stacked = (1 - t * 2).clamp(0.0, 1.0), inline = (t * 2 - 1).clamp(0.0, 1.0);
    final finds = _Stat(icon: Icons.verified_rounded, value: '${me.totalVerifiedPicks}', label: 'знахідок', accent: p.accent);
    final points = _Stat(icon: Icons.star_rounded, value: '${me.rating}', label: 'балів', accent: p.accent);
    return DecoratedBox(
      // тло панелі: угорі — суцільне, під час гортання — напівпрозоре (без розмиття: воно гальмує)
      decoration: BoxDecoration(
        color: AppTheme.backgroundColor.withValues(alpha: lerp(1, 0.72)),
        border: Border(bottom: BorderSide(color: AppTheme.darkGreen.withValues(alpha: 0.10 * t))),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, top + 4, 16, 6),
        child: Stack(clipBehavior: Clip.none, children: [
          // фото профілю й маленькі фони — відходять угору й зникають
          Positioned(
            left: 98,
            top: -shrinkOffset * 0.6,
            width: 220,
            height: _row,
            child: Opacity(
              opacity: (1 - t * 1.6).clamp(0.0, 1.0),
              child: Transform.scale(
                scale: lerp(1, 0.6),
                alignment: Alignment.topCenter,
                child: _BigAvatar(me: me, accent: p.accent, avatar: avatar),
              ),
            ),
          ),
          Positioned(left: 0, top: lerp(10, 4), child: LevelBadge(levelId: level?.id, label: level?.label ?? '')),
          if (stacked > 0)
            Positioned(
              right: 0,
              top: 8,
              child: Opacity(opacity: stacked, child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [finds, const SizedBox(height: 6), points])),
            ),
          if (inline > 0)
            Positioned(right: 0, top: 4, child: Opacity(opacity: inline, child: Row(children: [finds, const SizedBox(width: 6), points]))),
          if (level != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              // під час гортання смужка з підписом отримує власну щільну підкладку — читається над темною полицею
              child: Container(
                padding: EdgeInsets.fromLTRB(lerp(0, 10), lerp(0, 5), lerp(0, 10), lerp(0, 3)),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFFBF0).withValues(alpha: lerp(0, 0.94)),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: _Progress(value: level.progress(me.rating), label: level.progressLabel, accent: p.accent),
              ),
            ),
        ]),
      ),
    );
  }
}

/// Велике фото профілю й чверть-дуга маленьких фонів унизу праворуч від нього.
class _BigAvatar extends StatelessWidget {
  const _BigAvatar({required this.me, required this.accent, required this.avatar});

  final Me me;
  final Color accent;
  final double avatar;

  @override
  Widget build(BuildContext context) {
    final cx = avatar / 2 + 4, cy = avatar / 2 + 4;
    const fw = 40.0, fh = 31.0;
    final r = avatar / 2 + 26;
    const angles = [6.0, 34.0, 62.0, 90.0];
    return Stack(clipBehavior: Clip.none, children: [
      Positioned(left: cx - avatar / 2, top: cy - avatar / 2, child: UserAvatar(avatar: me.avatar, size: avatar)),
      for (var i = 0; i < _owned.length; i++)
        Positioned(
          left: cx + r * math.cos(angles[i] * math.pi / 180) - fw / 2,
          top: cy + r * math.sin(angles[i] * math.pi / 180) - fh / 2,
          child: _MiniBg(id: _owned[i], selected: _owned[i] == me.equipped['profile_bg'], accent: accent, w: fw, h: fh),
        ),
    ]);
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.me});

  final Me me;

  @override
  Widget build(BuildContext context) {
    final level = me.level;
    final p = heroPalette(level?.id);
    final top = MediaQuery.paddingOf(context).top;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, top + 4, 16, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          height: 128,
          child: Stack(children: [
            // ліворуч угорі — рівень (де був заголовок «Профіль»)
            Positioned(left: 0, top: 10, child: LevelBadge(levelId: level?.id, label: level?.label ?? '')),
            // праворуч угорі — знахідки й бали (де була шестерня)
            Positioned(
              right: 0,
              top: 8,
              child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                _Stat(icon: Icons.verified_rounded, value: '${me.totalVerifiedPicks}', label: 'знахідок', accent: p.accent),
                const SizedBox(height: 6),
                _Stat(icon: Icons.star_rounded, value: '${me.rating}', label: 'балів', accent: p.accent),
              ]),
            ),
            // між ними — фото профілю трохи лівіше центру й куплені фони біля нього
            Positioned(left: 112, top: 0, width: 162, height: 128, child: _AvatarWithBackgrounds(me: me, equipped: me.equipped['profile_bg'], accent: p.accent, avatar: 104, cy: 62)),
          ]),
        ),
        if (level != null) ...[
          const SizedBox(height: 6),
          _Progress(value: level.progress(me.rating), label: level.progressLabel, accent: p.accent),
        ],
      ]),
    );
  }
}

/// Показник на кремовому тлі (у застосунку — світлий варіант [HeroStat]).
class _Stat extends StatelessWidget {
  const _Stat({required this.icon, required this.value, required this.label, required this.accent});

  final IconData icon;
  final String value, label;
  final Color accent;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: const Color(0xFFFFFBF0),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: accent.withValues(alpha: 0.55)),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 15, color: accent),
          const SizedBox(width: 5),
          Text(value, style: const TextStyle(fontFamily: AppTheme.serif, fontSize: 14, fontWeight: FontWeight.w800, color: AppTheme.darkGreen)),
          const SizedBox(width: 4),
          Text(label, style: TextStyle(fontSize: 12, color: AppTheme.darkGreen.withValues(alpha: 0.75))),
        ]),
      );
}

class _Progress extends StatelessWidget {
  const _Progress({required this.value, required this.label, required this.accent});

  final double value;
  final String label;
  final Color accent;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(value: value, minHeight: 6, color: accent, backgroundColor: AppTheme.darkGreen.withValues(alpha: 0.12)),
        ),
        const SizedBox(height: 3),
        Text(label, textAlign: TextAlign.center, style: TextStyle(fontSize: 11.5, color: AppTheme.darkGreen.withValues(alpha: 0.75))),
      ]);
}

class _Header extends StatelessWidget {
  const _Header({required this.me});

  final Me me;

  @override
  Widget build(BuildContext context) {
    final level = me.level;
    final p = heroPalette(level?.id);
    final top = MediaQuery.paddingOf(context).top;
    final equipped = me.equipped['profile_bg'];
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(bottom: Radius.circular(24)),
      child: Stack(children: [
        Positioned.fill(child: Image.asset(profileBgAsset(equipped)!, fit: BoxFit.cover)),
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.black.withValues(alpha: 0.30), Colors.black.withValues(alpha: 0.08), Colors.black.withValues(alpha: 0.60)],
                stops: const [0, 0.45, 1],
              ),
            ),
          ),
        ),
        Positioned(
          top: top + 2,
          right: 6,
          child: Icon(Icons.settings_rounded, color: heroCream.withValues(alpha: 0.92), size: 22, shadows: const [Shadow(color: Colors.black54, offset: Offset(0, 1))]),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(12, top + 6, 12, 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(
              height: 136,
              child: Row(children: [
                // рівень — ліворуч
                Expanded(
                  flex: 30,
                  child: Align(alignment: Alignment.centerLeft, child: FittedBox(child: LevelBadge(levelId: level?.id, label: level?.label ?? ''))),
                ),
                // фото профілю трохи лівіше центру + куплені фони біля нього
                SizedBox(width: 162, height: 136, child: _AvatarWithBackgrounds(me: me, equipped: equipped, accent: p.accent)),
                // знахідки й бали — праворуч, одне під одним
                Expanded(
                  flex: 34,
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                    FittedBox(child: HeroStat(icon: Icons.verified_rounded, value: '${me.totalVerifiedPicks}', label: 'знахідок', accent: p.accent)),
                    const SizedBox(height: 8),
                    FittedBox(child: HeroStat(icon: Icons.star_rounded, value: '${me.rating}', label: 'балів', accent: p.accent)),
                  ]),
                ),
              ]),
            ),
            Text.rich(
              TextSpan(children: [
                TextSpan(text: me.name ?? '', style: const TextStyle(fontFamily: AppTheme.serif, fontSize: 15, fontWeight: FontWeight.bold, color: heroCream)),
                if (me.handle != null) TextSpan(text: '  @${me.handle}', style: TextStyle(fontSize: 12, color: heroCream.withValues(alpha: 0.8))),
              ]),
              textAlign: TextAlign.center,
              style: const TextStyle(shadows: [Shadow(color: Colors.black87, blurRadius: 4)]),
            ),
            if (level != null) ...[
              const SizedBox(height: 6),
              HeroProgress(value: level.progress(me.rating), label: level.progressLabel, accent: p.accent),
            ],
          ]),
        ),
      ]),
    );
  }
}

/// Фото профілю й маленькі куплені фони в соснових рамках дугою праворуч від нього.
class _AvatarWithBackgrounds extends StatelessWidget {
  const _AvatarWithBackgrounds({required this.me, required this.equipped, required this.accent, this.avatar = 108, this.cy = 68});

  final Me me;
  final String? equipped;
  final Color accent;
  final double avatar, cy;

  @override
  Widget build(BuildContext context) {
    final cx = avatar / 2 + 6;
    const fw = 38.0, fh = 29.0;
    final r = avatar / 2 + 20;
    final angles = [-52.0, -17.0, 17.0, 52.0];
    return Stack(clipBehavior: Clip.none, children: [
      Positioned(left: cx - avatar / 2, top: cy - avatar / 2, child: UserAvatar(avatar: me.avatar, size: avatar)),
      for (var i = 0; i < _owned.length && i < angles.length; i++)
        Positioned(
          left: cx + r * math.cos(angles[i] * math.pi / 180) - fw / 2,
          top: cy + r * math.sin(angles[i] * math.pi / 180) - fh / 2,
          child: _MiniBg(id: _owned[i], selected: _owned[i] == equipped, accent: accent, w: fw, h: fh),
        ),
    ]);
  }
}

class _MiniBg extends StatelessWidget {
  const _MiniBg({required this.id, required this.selected, required this.accent, required this.w, required this.h});

  final String id;
  final bool selected;
  final Color accent;
  final double w, h;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: w,
        height: h,
        child: Stack(clipBehavior: Clip.none, children: [
          Positioned.fill(
            child: PineFrame(
              wood: 3,
              mat: 1.5,
              radius: 6,
              shadowDy: 2,
              child: Image.asset('assets/shop/profile_bg/${id}_thumb.webp', fit: BoxFit.cover),
            ),
          ),
          if (selected)
            Positioned(
              right: -5,
              bottom: -5,
              child: Container(
                width: 16,
                height: 16,
                decoration: BoxDecoration(color: AppTheme.darkGreen, shape: BoxShape.circle, border: Border.all(color: accent, width: 1.5)),
                child: const Icon(Icons.check_rounded, size: 11, color: heroCream),
              ),
            ),
        ]),
      );
}

const _demo = [
  ('first_find', 'Перша знахідка', 'finds', true, null),
  ('basket', 'Грибний кошик', 'finds', false, '7 з 10'),
  ('full_basket', 'Повний кошик', 'finds', false, '7 з 50'),
  ('first_hike', 'Перший похід', 'hikes', true, null),
  ('wanderer', 'Мандрівник', 'hikes', false, '4 з 10'),
  ('forest_veteran', 'Лісовий ветеран', 'hikes', false, null),
  ('recognizer', 'Розпізнавач', 'knowledge', true, null),
  ('spring_morels', 'Весняні зморшки', 'seasons', false, null),
  ('winter_honey', 'Зимові опеньки', 'seasons', false, null),
];

Map<String, dynamic> _trophiesFull() => {
      'trophies': [
        for (final t in _demo)
          {
            'id': t.$1, 'title': t.$2, 'group': t.$3, 'tier': 'bronze', 'tier_label': 'Бронза', 'how_label': '',
            'earned': t.$4, 'earned_at': t.$4 ? '2026-09-10T08:00:00Z' : null, 'progress_label': t.$5,
            'progress': 0.3, 'soon': false,
          },
      ],
      'earned_count': 3,
      'total': 24,
      'new_labels': [],
    };

void main() {
  setUpAll(_fonts);

  for (final (name, h, screen) in [
    ('profile_sticky_top', 892.0, const _StickyProfile()),
    ('profile_sticky_scrolled', 892.0, const _StickyProfile()),
  ]) {
    testWidgets(name, (tester) async {
      tester.view.physicalSize = Size(412, h) * 2;
      tester.view.devicePixelRatio = 2;
      tester.view.padding = const FakeViewPadding(top: 24 * 2);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          meProvider.overrideWith(() => FakeMe(Me.fromJson({...registered(), 'equipped': {'profile_bg': 'bg_fireflies', 'trophy_shelf': 'shelf_birch'}}))),
          trophiesProvider.overrideWith((ref) async => TrophiesOverview.fromJson(_trophiesFull())),
        ],
        child: MaterialApp(debugShowCheckedModeBanner: false, theme: AppTheme.lightTheme, home: screen),
      ));
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
        await tester.pump(const Duration(milliseconds: 150));
      }
      if (name.endsWith('scrolled')) {
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -330));
        await tester.pumpAndSettle();
      }
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/mock/$name.png'));
    });
  }
}
