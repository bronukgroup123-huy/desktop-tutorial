import 'package:flutter/material.dart';
import 'package:flutter_client/features/profile/profile_chest.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

/// «Лісова скриня» у вкладці «Профіль» (PO 2026-12-12): дерев'яні спили з речами грибника замість списку плиток.

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  late List<String> taps;

  Widget chest({int requests = 0, bool reduce = false}) {
    taps = [];
    ChestEntry e(String key, ChestItem item, String label, {int? badge, String? tag}) => ChestEntry(
        key: ValueKey(key), item: item, label: label, semantics: label, badge: badge, tag: tag, onTap: () => taps.add(key));
    return MediaQuery(
      data: MediaQueryData(size: const Size(400, 800), disableAnimations: reduce),
      child: MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: ProfileChest(entries: [
              e('profile-shop', ChestItem.shop, 'Магазин'),
              e('profile-gifts', ChestItem.gifts, 'Подарунки', tag: 'скоро'),
              e('profile-friends', ChestItem.friends, 'Друзі', badge: requests),
              e('profile-shared-picks', ChestItem.sharedPicks, 'Точки від друзів'),
              e('profile-learn', ChestItem.learn, 'Навчання'),
              e('profile-settings', ChestItem.settings, 'Налаштування'),
            ]),
          ),
        ),
      ),
    );
  }

  testWidgets('Шість спилів у сітці по три; бирка запитів у друзі лише коли вони є; «скоро» під подарунками', (tester) async {
    await tester.pumpWidget(chest(requests: 2));
    for (final k in ['profile-shop', 'profile-gifts', 'profile-friends', 'profile-shared-picks', 'profile-learn', 'profile-settings']) {
      expect(find.byKey(ValueKey(k)), findsOneWidget, reason: k);
    }
    // по три в ряд
    final shop = tester.getTopLeft(find.byKey(const ValueKey('profile-shop')));
    expect(tester.getTopLeft(find.byKey(const ValueKey('profile-friends'))).dy, shop.dy);
    expect(tester.getTopLeft(find.byKey(const ValueKey('profile-shared-picks'))).dy, greaterThan(shop.dy));
    expect(find.descendant(of: find.byKey(const ValueKey('chest-badge-friends')), matching: find.text('2')), findsOneWidget);
    expect(find.text('скоро'), findsOneWidget);

    await tester.pumpWidget(chest());
    expect(find.byKey(const ValueKey('chest-badge-friends')), findsNothing);
  });

  testWidgets('Дотик: річ оживає, екран відкривається трохи згодом; у спокої кадрів немає', (tester) async {
    await tester.pumpWidget(chest());
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse, reason: 'у спокої нічого не малюється заново');
    await tester.tap(find.byKey(const ValueKey('profile-learn')));
    await tester.pump(const Duration(milliseconds: 100));
    expect(taps, isEmpty, reason: 'спершу книга починає гортати сторінку');
    await tester.pump(kChestNavDelay);
    expect(taps, ['profile-learn']);
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse, reason: 'після оживання — знову спокій');
  });

  testWidgets('«Зменшити анімацію» — одразу перехід, без руху', (tester) async {
    await tester.pumpWidget(chest(reduce: true));
    await tester.tap(find.byKey(const ValueKey('profile-settings')));
    expect(taps, ['profile-settings']);
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('Кожну річ можна намалювати в будь-якій фазі оживання (без винятків)', (tester) async {
    for (final item in ChestItem.values) {
      for (final v in [0.0, 0.25, 0.5, 0.75, 1.0]) {
        await tester.pumpWidget(Center(
          child: SizedBox(width: 82, height: 82, child: CustomPaint(painter: ChestPainter(item, AlwaysStoppedAnimation(v)))),
        ));
        expect(tester.takeException(), isNull, reason: '$item @ $v');
      }
    }
  });
}
