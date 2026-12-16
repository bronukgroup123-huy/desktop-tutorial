import 'package:flutter/material.dart';
import 'package:flutter_client/data/models/me.dart';
import 'package:flutter_client/data/models/shop.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/features/rewards/reward_fx.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'data/models_test.dart' show meJson;
import 'profile_test.dart' show FakeMe;

/// Анімація нарахувань (PO 2026-12-16): монетки летять у банку, краплі — у шкалу рівня.
void main() {
  Me me({bool guest = false, int rating = 45}) => Me.fromJson({
        ...meJson(),
        'is_guest': guest,
        'rating': rating,
        'level': {'id': 'novice', 'label': 'Новачок', 'from': 0, 'to': 49, 'next_label': 'Слідопит', 'progress_label': '45 з 50'},
      });

  Future<void> pump(WidgetTester tester, {required Me user, int? balance, bool reduce = false, required void Function(BuildContext) onTap}) =>
      tester.pumpWidget(ProviderScope(
        overrides: [
          meProvider.overrideWith(() => FakeMe(user)),
          if (balance != null) sporesProvider.overrideWith((ref) async => SporesOverview(balance: balance, balanceLabel: '$balance спор')),
        ],
        child: MediaQuery(
          data: MediaQueryData(size: const Size(400, 800), disableAnimations: reduce),
          child: MaterialApp(
            builder: (context, child) => RewardFxLayer(child: child!),
            home: Consumer(builder: (context, ref, _) {
              // профіль і баланс уже завантажені, як у застосунку
              ref.watch(meProvider);
              ref.watch(sporesProvider);
              return Scaffold(
                body: Center(
                  child: Builder(
                    builder: (button) => TextButton(onPressed: () => onTap(button), child: const Text('go')),
                  ),
                ),
              );
            }),
          ),
        ),
      ));

  // дотик → черга → наступний кадр бере нарахування → ще кадр запускає годинник
  Future<void> start(WidgetTester tester) async {
    await tester.tap(find.text('go'));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  test('кількість монеток: по одній до 5, далі не більше 8', () {
    expect([for (final n in [1, 3, 5, 6, 10, 11, 20, 50, -30]) rewardTokenCount(n)], [1, 3, 5, 6, 6, 7, 7, 8, 8]);
    final tl = RewardTimeline(3);
    expect(tl.arrivedAt(tl.arrive(0) - 1.0), 0);
    expect(tl.arrivedAt(tl.arrive(2).toDouble()), 3);
  });

  testWidgets('+5 спор: монетки летять у банку, лічильник 100 → 105, потім усе зникає', (tester) async {
    await pump(tester, user: me(), balance: 100, onTap: (c) => showReward(c, RewardCurrency.spores, 5, balanceAfter: 105, label: 'за сертифікат'));
    await tester.pump();
    await start(tester);
    expect(find.byKey(const ValueKey('reward-jar')), findsOneWidget);
    expect(find.text('100'), findsOneWidget);
    expect(find.text('+5 спор'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byKey(const ValueKey('reward-token-0')), findsOneWidget, reason: 'перша монетка в польоті');
    final tl = RewardTimeline(5);
    await tester.pump(Duration(milliseconds: tl.lastArrival - 600 + 20));
    expect(find.text('105'), findsOneWidget);
    expect(find.text('за сертифікат'), findsOneWidget);
    expect(find.byKey(const ValueKey('reward-token-0')), findsNothing);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('reward-jar')), findsNothing);
  });

  testWidgets('витрата: −30 спор, монетки з банки, 100 → 70', (tester) async {
    await pump(tester, user: me(), balance: 100, onTap: (c) => showReward(c, RewardCurrency.spores, -30, balanceAfter: 70));
    await tester.pump();
    await start(tester);
    expect(find.text('−30 спор'), findsOneWidget);
    await tester.pump(Duration(milliseconds: RewardTimeline(8).lastArrival));
    expect(find.text('70'), findsOneWidget);
    await tester.pumpAndSettle();
  });

  testWidgets('бали: краплі в шкалу, перейшли межу — «Новий рівень»', (tester) async {
    await pump(tester, user: me(rating: 45), onTap: (c) => showReward(c, RewardCurrency.points, 10));
    await tester.pump();
    await start(tester);
    expect(find.byKey(const ValueKey('reward-plank')), findsOneWidget);
    expect(find.text('45 балів'), findsOneWidget);
    expect(find.text('+10 балів'), findsOneWidget);
    await tester.pump(Duration(milliseconds: RewardTimeline(6).lastArrival));
    expect(find.text('Новий рівень: Слідопит'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('reward-plank')), findsNothing);
  });

  testWidgets('гість — нічого не показується, черга порожніє', (tester) async {
    late ProviderContainer c;
    await pump(tester, user: me(guest: true), balance: 0, onTap: (ctx) {
      c = ProviderScope.containerOf(ctx);
      showReward(ctx, RewardCurrency.spores, 5);
    });
    await tester.pump();
    await tester.tap(find.text('go'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const ValueKey('reward-jar')), findsNothing);
    expect(c.read(rewardFxProvider), isEmpty);
  });

  testWidgets('«менше руху» — банка з підсумком, без польоту монеток', (tester) async {
    await pump(tester, user: me(), balance: 100, reduce: true, onTap: (c) => showReward(c, RewardCurrency.spores, 3, balanceAfter: 103));
    await tester.pump();
    await start(tester);
    expect(find.text('103'), findsOneWidget);
    expect(find.byKey(const ValueKey('reward-token-0')), findsNothing);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('reward-jar')), findsNothing);
  });

  testWidgets('два нарахування — по черзі', (tester) async {
    await pump(tester, user: me(), balance: 100, onTap: (c) {
      showReward(c, RewardCurrency.spores, 2, balanceAfter: 102);
      showReward(c, RewardCurrency.points, 3);
    });
    await tester.pump();
    await start(tester);
    expect(find.byKey(const ValueKey('reward-jar')), findsOneWidget);
    expect(find.byKey(const ValueKey('reward-plank')), findsNothing);
    await tester.pump(Duration(milliseconds: RewardTimeline(2).total));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const ValueKey('reward-plank')), findsOneWidget);
    await tester.pumpAndSettle();
  });
}
