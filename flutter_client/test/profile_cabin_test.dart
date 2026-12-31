import 'package:flutter/material.dart';
import 'package:flutter_client/features/cat/cat_life.dart';
import 'package:flutter_client/features/cat/cat_clip.dart';
import 'package:flutter_client/features/cat/cat_stage.dart';
import 'package:flutter_client/features/profile/cabin_window.dart';
import 'package:flutter_client/features/profile/profile_cabin.dart';
import 'package:flutter_client/features/profile/profile_chest.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

/// «Хатинка грибника» (PO 2026-12-12): одна картина кімнати, шафа на стіні, кнопки — речі на столі, ліхтар і кіт.

void main() {
  // кіт (PO 2026-12-17) — один на весь застосунок; у тесті — свій, з нерухомим часом
  const catNow = 1797000000000;
  late CatLife catLife;
  setUp(() {
    catLife = CatLife(now: () => catNow, seed: 1);
    CatLife.debugInstance = catLife;
  });
  tearDown(() => CatLife.debugInstance = null);
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  late List<String> taps;

  Widget scene({double cabinet = 492, bool reduce = false, double width = 412, bool hidden = false, bool backWall = true}) {
    taps = [];
    ChestEntry e(String key, ChestItem item, String label, {int? badge, String? tag}) => ChestEntry(
        key: ValueKey(key), item: item, label: label, semantics: label, badge: badge, tag: tag, onTap: () => taps.add(key));
    return MediaQuery(
      data: MediaQueryData(size: Size(width, 900), disableAnimations: reduce),
      child: MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SizedBox(
              width: width,
              child: CabinScene(
                cat: true,
                onCabinetSettings: () => taps.add('cabinet-settings'),
                cabinetHidden: hidden,
                cabinetBackWall: backWall,
                cabinet: SizedBox(key: const ValueKey('cabinet'), width: double.infinity, height: cabinet),
                entries: [
                  e('profile-shop', ChestItem.shop, 'Магазин'),
                  e('profile-gifts', ChestItem.gifts, 'Подарунки', tag: 'скоро'),
                  e('profile-friends', ChestItem.friends, 'Друзі', badge: 2),
                  e('profile-shared-picks', ChestItem.sharedPicks, 'Точки від друзів'),
                  e('profile-learn', ChestItem.learn, 'Навчання'),
                  e('profile-settings', ChestItem.settings, 'Налаштування'),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('Речі лежать на столі під шафою у два ряди; задній ряд вищий і менший', (tester) async {
    for (final w in [360.0, 412.0, 430.0]) {
      tester.view.physicalSize = Size(w, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(scene(width: w));
      final cabinetBottom = tester.getBottomLeft(find.byKey(const ValueKey('cabinet'))).dy;
      final shop = tester.getRect(find.byKey(const ValueKey('profile-shop')));
      final picks = tester.getRect(find.byKey(const ValueKey('profile-shared-picks')));
      expect(shop.top, greaterThan(cabinetBottom - 30), reason: 'речі — на столі, не на шафі ($w)');
      expect(picks.top, greaterThan(shop.top), reason: 'передній ряд нижче ($w)');
      expect(tester.getRect(find.byKey(const ValueKey('profile-friends'))).top, shop.top);
      expect(find.descendant(of: find.byKey(const ValueKey('chest-badge-friends')), matching: find.text('2')), findsOneWidget);
      expect(find.text('скоро'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  void tall(WidgetTester tester) {
    tester.view.physicalSize = const Size(412, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  testWidgets('two rapid taps on a cabin object execute one delayed action', (tester) async {
    tall(tester);
    await tester.pumpWidget(scene(cabinet: 200));
    final shop = find.byKey(const ValueKey('profile-shop'));
    await tester.tap(shop);
    await tester.tap(shop);
    await tester.pump(kChestNavDelay);
    debugPrint('Cabin action calls for two rapid taps: ${taps.length}');
    expect(taps, ['profile-shop']);
    await tester.pump(kChestTapAnim);
    await tester.tap(shop);
    await tester.pump(kChestNavDelay);
    expect(taps, ['profile-shop', 'profile-shop']);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Шафа на всю стіну; кнопка на рамі', (tester) async {
    for (final w in [360.0, 412.0, 430.0]) {
      tester.view.physicalSize = Size(w, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(scene(width: w));
      final cab = tester.getRect(find.byKey(const ValueKey('cabinet')));
      // шафа на всю стіну (PO 2026-12-13): закриває віконце й полицю з консервацією
      expect(cab.width, closeTo(w * 0.96, 0.5), reason: '$w');
      expect(cab.left, closeTo(w * 0.02, 0.5), reason: '$w');
      final gear = tester.getRect(find.byKey(const ValueKey('cabinet-settings-button')));
      expect(gear.size, const Size(48, 48));
      expect(gear.right, closeTo(cab.right, 0.5));
    }
    await tester.tap(find.byKey(const ValueKey('cabinet-settings-button')));
    expect(taps, ['cabinet-settings']);
  });

  testWidgets('«Прибрати трофеї»: шафи немає, стіл на тому самому місці, кнопка налаштувань і ліхтар лишаються', (tester) async {
    tall(tester);
    await tester.pumpWidget(scene(cabinet: 200));
    final table = tester.getTopLeft(find.byKey(const ValueKey('profile-shop'))).dy;
    expect(find.byKey(const ValueKey('cabin-lantern')), findsNothing, reason: 'ліхтар на стіні — за шафою із задньою стінкою');
    await tester.pumpWidget(scene(cabinet: 200, hidden: true));
    expect(find.byKey(const ValueKey('cabinet')), findsNothing);
    expect(tester.getTopLeft(find.byKey(const ValueKey('profile-shop'))).dy, closeTo(table, 0.5), reason: 'стіна тієї самої висоти');
    expect(find.byKey(const ValueKey('cabin-lantern')), findsOneWidget, reason: 'ліхтар біля віконця');
    await tester.tap(find.byKey(const ValueKey('cabinet-settings-button')));
    expect(taps, ['cabinet-settings']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Коротка шафа висить угорі стіни й закриває віконце: віконця за шафою не малюємо', (tester) async {
    tall(tester);
    await tester.pumpWidget(scene(cabinet: 120));
    expect(tester.getTopLeft(find.byKey(const ValueKey('cabinet'))).dy, closeTo(kCabinCabinetTop, 0.5));
    expect(find.byType(CabinWindow), findsNothing);
    await tester.pumpWidget(scene(cabinet: 120, hidden: true));
    expect(find.byType(CabinWindow), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Шафа без задньої стінки: крізь неї видно віконце й ліхтар на стіні (PO 2026-12-14)', (tester) async {
    tall(tester);
    await tester.pumpWidget(scene(cabinet: 300, backWall: false));
    expect(find.byKey(const ValueKey('cabinet')), findsOneWidget);
    expect(find.byType(CabinWindow), findsOneWidget);
    expect(find.byKey(const ValueKey('cabin-lantern')), findsOneWidget);
    // віконце й ліхтар — за шафою (раніше в дереві)
    final stack = find.byKey(const ValueKey('profile-cabin'));
    final order = [for (final e in find.descendant(of: stack, matching: find.byWidgetPredicate((w) => w is CabinWindow || w.key == const ValueKey('cabinet'))).evaluate()) e.widget];
    expect(order.first, isA<CabinWindow>());
  });

  testWidgets('Дотик до речі: оживає, екран — трохи згодом; ліхтар і кіт оживають і знову стихають', (tester) async {
    tall(tester);
    catLife.debugSleepIn(CatRoom.profile, at: catNow);
    await tester.pumpWidget(scene(hidden: true));
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse, reason: 'у спокої нічого не малюється заново');
    await tester.tap(find.byKey(const ValueKey('profile-learn')));
    await tester.pump(const Duration(milliseconds: 100));
    expect(taps, isEmpty);
    await tester.pump(kChestNavDelay);
    expect(taps, ['profile-learn']);
    await tester.pumpAndSettle();

    // кіт спить біля буржуйки нерухомо; дотик — ворушиться (три дотики будять — test/cat_stage_test.dart)
    catLife.debugSleepIn(CatRoom.profile, at: catNow);
    await tester.pump();
    final cat = tester.state<CabinCatStageState>(find.byType(CabinCatStage));
    expect(cat.pose!.clip, CatClipId.sleep);
    expect(tester.binding.hasScheduledFrame, isFalse, reason: 'сплячий кіт нерухомий');
    final box = tester.renderObject<RenderBox>(find.byType(CabinCatStage));
    expect(cat.sleepingBody()!.center.dx, greaterThan(412 * 0.6), reason: 'праворуч, біля буржуйки');
    await tester.tapAt(box.localToGlobal(cat.sleepingBody()!.center));
    await tester.pump();
    expect(cat.taps, 1);
    expect(cat.pose!.clip, CatClipId.stir);

    await tester.tap(find.byKey(const ValueKey('cabin-lantern')));
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.binding.hasScheduledFrame, isTrue, reason: 'ліхтар гойдається');
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('«Зменшити анімацію» — одразу перехід; кіт і ліхтар не рухаються', (tester) async {
    tall(tester);
    await tester.pumpWidget(scene(reduce: true, hidden: true));
    await tester.tap(find.byKey(const ValueKey('profile-settings')));
    expect(taps, ['profile-settings']);
    catLife.debugSleepIn(CatRoom.profile, at: catNow);
    await tester.pump();
    final cat = tester.state<CabinCatStageState>(find.byType(CabinCatStage));
    final box = tester.renderObject<RenderBox>(find.byType(CabinCatStage));
    await tester.tapAt(box.localToGlobal(cat.sleepingBody()!.center));
    await tester.tap(find.byKey(const ValueKey('cabin-lantern')));
    await tester.pump(const Duration(seconds: 2));
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(cabinCatClock.isRunning, isFalse, reason: 'годинник кота стоїть');
    expect(cat.pose!.clip, CatClipId.sleep, reason: 'без руху — кіт спить, як спав');
  });
}
