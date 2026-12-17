import 'package:flutter/material.dart';
import 'package:flutter_client/data/models/me.dart';
import 'package:flutter_client/data/models/shop.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/features/rewards/reward_fx.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'data/models_test.dart' show meJson;
import 'profile_test.dart' show FakeMe;

/// Анімація нарахувань (PO 2026-12-16): монетки — у табличку спор (без неї — банка зліва знизу),
/// краплі — у шкалу рівня, що вже є на екрані.
void main() {
  Me me({bool guest = false, int rating = 45}) => Me.fromJson({
        ...meJson(),
        'is_guest': guest,
        'rating': rating,
        'level': {'id': 'novice', 'label': 'Новачок', 'from': 0, 'to': 49, 'next_label': 'Слідопит', 'progress_label': '45 з 50'},
      });

  /// Шкала рівня й табличка спор — як у профілі та магазині.
  Widget levelBar() => RewardTarget(
        currency: RewardCurrency.points,
        builder: (context, live) => SizedBox(
          width: 200,
          height: 20,
          child: Text(live?.note ?? 'fill ${(live?.fill ?? 0.9).toStringAsFixed(2)}', key: const ValueKey('bar')),
        ),
      );
  Widget sporesPlaque() => RewardTarget(
        currency: RewardCurrency.spores,
        builder: (context, live) => Text('plaque ${live?.value ?? 100}', key: const ValueKey('plaque')),
      );

  Future<void> pump(
    WidgetTester tester, {
    required Me user,
    int? balance,
    bool reduce = false,
    List<Widget> targets = const [],
    required void Function(BuildContext) onTap,
  }) =>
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
                body: Column(children: [
                  const SizedBox(height: 60),
                  ...targets,
                  const Spacer(),
                  Builder(builder: (button) => TextButton(onPressed: () => onTap(button), child: const Text('go'))),
                  const SizedBox(height: 200),
                ]),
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
    expect(tl.launchedAt(tl.launch(1).toDouble()), 2);
  });

  testWidgets('+5 спор без таблички: банка зліва знизу, 100 → 105, потім зникає', (tester) async {
    await pump(tester, user: me(), balance: 100, onTap: (c) => showReward(c, RewardCurrency.spores, 5, balanceAfter: 105, label: 'за сертифікат'));
    await tester.pump();
    await start(tester);
    final jar = find.byKey(const ValueKey('reward-jar'));
    expect(jar, findsOneWidget);
    final r = tester.getRect(jar);
    expect(r.left, lessThan(40), reason: 'зліва');
    expect(r.center.dy, greaterThan(400), reason: 'знизу');
    expect(find.text('100'), findsOneWidget);
    expect(find.text('+5 спор'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byKey(const ValueKey('reward-token-0')), findsOneWidget, reason: 'перша монетка в польоті');
    final tl = RewardTimeline(5);
    await tester.pump(Duration(milliseconds: tl.lastArrival - 600 + 20));
    expect(find.text('105'), findsOneWidget);
    expect(find.text('за сертифікат'), findsOneWidget);
    expect(find.byKey(const ValueKey('reward-token-0')), findsNothing);
    await tester.pumpAndSettle();
    expect(jar, findsNothing);
  });

  testWidgets('табличка спор на екрані: монетки летять у неї, банки немає; купівля — число зменшується', (tester) async {
    await pump(tester,
        user: me(),
        balance: 100,
        targets: [sporesPlaque()],
        onTap: (c) => showReward(c, RewardCurrency.spores, -30, balanceAfter: 70));
    await tester.pump();
    await start(tester);
    expect(find.byKey(const ValueKey('reward-jar')), findsNothing);
    expect(find.text('−30 спор'), findsOneWidget, reason: '«−N» над табличкою');
    await tester.pump(Duration(milliseconds: RewardTimeline(8).lastArrival));
    expect(find.text('plaque 70'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('plaque 100'), findsOneWidget, reason: 'після анімації — знову з даних');
  });

  testWidgets('профіль: банки немає — спори летять на баланс спор, і з-під діалогу сертифіката (підсвічено)', (tester) async {
    late BuildContext ctx;
    await pump(tester,
        user: me(),
        balance: 100,
        targets: [
          const RewardTarget.noJar(),
          Align(
            alignment: Alignment.centerLeft,
            child: RewardTarget(
              currency: RewardCurrency.spores,
              underDialogs: true,
              builder: (context, live) => Text('pill ${live?.value ?? 100}', key: const ValueKey('pill')),
            ),
          ),
        ],
        onTap: (c) => ctx = c);
    await tester.pump();
    await tester.tap(find.text('go'));
    // діалог (як збільшений сертифікат), з нього — нагорода
    showDialog<void>(context: ctx, builder: (d) => Center(child: Builder(builder: (b) => TextButton(onPressed: () => showReward(b, RewardCurrency.spores, 50, balanceAfter: 150), child: const Text('claim')))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('claim'));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('reward-jar')), findsNothing, reason: 'у профілі банки немає');
    await tester.pump(Duration(milliseconds: RewardTimeline(8).lastArrival));
    expect(find.text('pill 150'), findsOneWidget, reason: 'лічильник на плашці виріс');
    await tester.pumpAndSettle();
    expect(find.text('pill 100'), findsOneWidget, reason: 'після анімації — знову з даних');
  });

  testWidgets('профіль: плашки балансу не видно — монетки летять і гаснуть, банки немає', (tester) async {
    await pump(tester,
        user: me(),
        balance: 100,
        targets: [const RewardTarget.noJar()],
        onTap: (c) => showReward(c, RewardCurrency.spores, 3, balanceAfter: 103));
    await tester.pump();
    await start(tester);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const ValueKey('reward-jar')), findsNothing);
    expect(find.byKey(const ValueKey('reward-token-0')), findsOneWidget, reason: 'монетки летять');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('reward-jar')), findsNothing);
  });

  testWidgets('бали чекають, доки видно шкалу; перейшли межу — «Новий рівень» на шкалі', (tester) async {
    final show = ValueNotifier(false);
    await pump(tester,
        user: me(rating: 45),
        targets: [ValueListenableBuilder<bool>(valueListenable: show, builder: (_, s, __) => s ? levelBar() : const SizedBox())],
        onTap: (c) => showReward(c, RewardCurrency.points, 10));
    await tester.pump();
    await start(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(const ValueKey('reward-token-0')), findsNothing, reason: 'шкали немає — чекає');
    final c = ProviderScope.containerOf(tester.element(find.text('go')));
    expect(c.read(rewardFxProvider), hasLength(1));
    show.value = true; // повернулись у профіль
    await tester.pump();
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(c.read(rewardFxProvider), isEmpty);
    expect(find.text('+10 балів'), findsOneWidget);
    expect(find.text('fill 0.90'), findsOneWidget, reason: 'шкала з 45 з 50');
    await tester.pump(Duration(milliseconds: RewardTimeline(6).lastArrival));
    expect(find.text('Новий рівень: Слідопит'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('Новий рівень: Слідопит'), findsNothing);
  });

  testWidgets('гість — нічого не показується, черга порожніє', (tester) async {
    late ProviderContainer c;
    await pump(tester, user: me(guest: true), balance: 0, onTap: (ctx) {
      c = ProviderScope.containerOf(ctx);
      showReward(ctx, RewardCurrency.spores, 5);
    });
    await tester.pump();
    await start(tester);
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
    await pump(tester, user: me(), balance: 100, targets: [levelBar()], onTap: (c) {
      showReward(c, RewardCurrency.spores, 2, balanceAfter: 102);
      showReward(c, RewardCurrency.points, 3);
    });
    await tester.pump();
    await start(tester);
    expect(find.byKey(const ValueKey('reward-jar')), findsOneWidget);
    expect(find.text('+3 бали'), findsNothing);
    await tester.pump(Duration(milliseconds: RewardTimeline(2).total));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byKey(const ValueKey('reward-jar')), findsNothing);
    expect(find.text('+3 бали'), findsOneWidget);
    await tester.pumpAndSettle();
  });
}
