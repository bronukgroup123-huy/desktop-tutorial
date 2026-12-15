import 'package:flutter/material.dart';
import 'package:flutter_client/data/models/shop.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/features/shop/cabin_room.dart';
import 'package:flutter_client/features/shop/spores_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> sporesJson({int balance = 75, List<Map<String, dynamic>> history = const []}) => {
      'balance': balance,
      'balance_label': '$balance спор',
      'history': history,
      'pending': [],
      'rejected': [],
      'earn': [
        for (final id in ['safe_hike', 'checklist', 'trophy', 'referral', 'download', 'certificate', 'future_kind'])
          {'id': id, 'label': 'Спосіб $id', 'amount_label': '+5', 'limit_label': 'раз на добу'},
      ],
      'note': 'Спори — для прикрас і подарунків.',
    };

Widget host(Map<String, dynamic> json) => ProviderScope(
      overrides: [sporesProvider.overrideWith((ref) async => SporesOverview.fromJson(json))],
      child: const MaterialApp(home: SporesScreen()),
    );

void main() {
  // PO 2026-12-14: «Спори» — горище-сушарня в стилі хатинки
  test('банка: порожня — на донці, росте з балансом, ніколи не через край', () {
    expect(sporeJarFill(0), closeTo(0.06, 1e-9));
    expect(sporeJarFill(10), greaterThan(sporeJarFill(0)));
    expect(sporeJarFill(500), greaterThan(sporeJarFill(100)));
    expect(sporeJarFill(1000000), lessThanOrEqualTo(0.92));
  });

  test('кожен спосіб заробити має свій малюнок; невідомий — без малюнка', () {
    for (final id in ['safe_hike', 'checklist', 'trophy', 'referral', 'download', 'certificate']) {
      expect(sporesEarnArt(id), startsWith('assets/spores/earn_'), reason: id);
    }
    expect(sporesEarnArt('future_kind'), isNull);
  });

  testWidgets('горище на тлі, табличка «Спори», банка з балансом, аркуші з латунними жетонами, амбарна книга, латунна табличка', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(host(sporesJson(history: [
      {'delta': 15, 'delta_label': '+15', 'label': 'Безпечний похід', 'date_label': '1 груд.'},
      {'delta': -60, 'delta_label': '−60', 'label': 'Покупка в магазині', 'date_label': '30 лист.'},
    ])));
    await tester.pumpAndSettle();
    expect(find.byType(CabinRoom), findsOneWidget);
    expect(tester.widget<Image>(find.byKey(const ValueKey('spores-attic'))).image, const AssetImage(kAtticAsset));
    expect(find.descendant(of: find.byType(CabinSign), matching: find.text('Спори')), findsOneWidget);
    expect(find.byType(SporeJar), findsOneWidget);
    expect(find.text('75 спор'), findsOneWidget);
    expect(find.byKey(const ValueKey('spores-earn-safe_hike')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('spores-earn-safe_hike')), matching: find.byType(SporeToken)), findsOneWidget);
    await tester.scrollUntilVisible(find.byKey(const ValueKey('spores-ledger')), 300, scrollable: find.byType(Scrollable).first);
    expect(find.text('−60'), findsOneWidget);
    await tester.scrollUntilVisible(find.byKey(const ValueKey('spores-note')), 300, scrollable: find.byType(Scrollable).first);
    expect(find.byType(BrassPlate), findsOneWidget);
  });

  testWidgets('дотик по банці — вона хитається й заспокоюється; у «зменшити анімацію» — нерухома', (tester) async {
    await tester.pumpWidget(host(sporesJson()));
    await tester.pumpAndSettle();
    double angle() => tester.widget<Transform>(find.byKey(const ValueKey('spores-jar-swing'))).transform.getRotation().entry(1, 0);
    expect(angle(), 0);
    await tester.tap(find.byType(SporeJar));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(angle().abs(), greaterThan(0.005));
    await tester.pumpAndSettle();
    expect(angle(), 0);

    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(host(sporesJson()));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(SporeJar));
    await tester.pump(const Duration(milliseconds: 120));
    expect(angle(), 0);
  });
}
