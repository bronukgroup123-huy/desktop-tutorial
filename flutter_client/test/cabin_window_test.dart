import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_client/features/profile/cabin_window.dart';
import 'package:flutter_client/features/profile/profile_cabin.dart';
import 'package:flutter_client/features/profile/profile_chest.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

/// Віконце хатинки й ліхтар за порою року й доби (PO 2026-12-13).
void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  test('Пора року — за місяцем', () {
    expect(cabinSeasonOf(DateTime(2026, 12, 13)), CabinSeason.winter);
    expect(cabinSeasonOf(DateTime(2027, 2, 28)), CabinSeason.winter);
    expect(cabinSeasonOf(DateTime(2027, 3, 1)), CabinSeason.spring);
    expect(cabinSeasonOf(DateTime(2027, 7, 1)), CabinSeason.summer);
    expect(cabinSeasonOf(DateTime(2026, 10, 1)), CabinSeason.autumn);
  });

  test('Пора доби — за сходом і заходом сонця цього місяця; ліхтар світить з вечора до ранку', () {
    // грудень: захід ≈ 16:00
    expect(cabinDayPartOf(DateTime(2026, 12, 13, 12)), CabinDayPart.day);
    expect(cabinDayPartOf(DateTime(2026, 12, 13, 15, 30)), CabinDayPart.evening);
    expect(cabinDayPartOf(DateTime(2026, 12, 13, 20)), CabinDayPart.night);
    expect(cabinDayPartOf(DateTime(2026, 12, 13, 3)), CabinDayPart.night);
    expect(cabinDayPartOf(DateTime(2026, 12, 13, 7, 40)), CabinDayPart.evening, reason: 'світанок');
    // червень: о 20:00 ще день, о 21:00 — вечір
    expect(cabinDayPartOf(DateTime(2027, 6, 20, 19)), CabinDayPart.day);
    expect(cabinDayPartOf(DateTime(2027, 6, 20, 21)), CabinDayPart.evening);
    expect(cabinLanternLit(DateTime(2026, 12, 13, 12)), isFalse);
    expect(cabinLanternLit(DateTime(2026, 12, 13, 15, 30)), isTrue);
    expect(cabinLanternLit(DateTime(2026, 12, 13, 23)), isTrue);
  });

  test('Для кожної пори року й доби є картинка віконця', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    for (final m in [1, 4, 7, 10]) {
      for (final h in [3, 12]) {
        final asset = cabinWindowAsset(DateTime(2026, m, 15, h));
        expect((await rootBundle.load(asset)).lengthInBytes, greaterThan(1000), reason: asset);
      }
    }
    for (final s in CabinSeason.values) {
      for (final d in CabinDayPart.values) {
        expect((await rootBundle.load('assets/profile/window/window_${s.name}_${d.name}.webp')).lengthInBytes, greaterThan(1000));
      }
    }
    expect((await rootBundle.load(kCabinLanternOff)).lengthInBytes, greaterThan(1000));
  });

  testWidgets('CabinClock pauses when tab is hidden and refreshes on return', (tester) async {
    var reads = 0;
    var now = DateTime(2026, 12, 13, 12);
    DateTime clock() {
      reads++;
      return now;
    }
    Widget app(bool visible) => MaterialApp(
          home: TickerMode(
            enabled: visible,
            child: CabinClock(
              clock: clock,
              builder: (_, at) => Text(cabinDayPartOf(at).name),
            ),
          ),
        );
    await tester.pumpWidget(app(true));
    expect(find.text('day'), findsOneWidget);
    await tester.pumpWidget(app(false));
    final before = reads;
    now = DateTime(2026, 12, 13, 20);
    await tester.pump(const Duration(minutes: 15));
    final hiddenReads = reads - before;
    debugPrint('CabinClock reads during 15 minutes hidden: $hiddenReads');
    expect(hiddenReads, 0);
    await tester.pumpWidget(app(true));
    expect(find.text('night'), findsOneWidget);
    final visible = reads;
    await tester.pump(const Duration(minutes: 5));
    expect(reads - visible, 1);
    await tester.pumpWidget(const SizedBox());
  });

  Widget scene(DateTime now, {bool hidden = true}) => MediaQuery(
        data: const MediaQueryData(size: Size(412, 1600)),
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: SizedBox(
                width: 412,
                child: CabinScene(
                  clock: () => now,
                  cabinetHidden: hidden,
                  onCabinetSettings: () {},
                  cabinet: const SizedBox(height: 300, width: double.infinity),
                  entries: [ChestEntry(key: const ValueKey('e'), item: ChestItem.shop, label: 'Магазин', semantics: 'Магазин', onTap: () {})],
                ),
              ),
            ),
          ),
        ),
      );

  testWidgets('Зимовий вечір — вечірнє віконце й запалений ліхтар; удень — денне віконце й погашений', (tester) async {
    tester.view.physicalSize = const Size(412, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(scene(DateTime(2026, 12, 13, 16, 10)));
    expect(find.byKey(const ValueKey('cabin-window:assets/profile/window/window_winter_evening.webp')), findsOneWidget);
    expect(find.image(const AssetImage(kCabinLantern)), findsOneWidget);
    await tester.pumpWidget(scene(DateTime(2027, 7, 1, 12)));
    expect(find.byKey(const ValueKey('cabin-window:assets/profile/window/window_summer_day.webp')), findsOneWidget);
    expect(find.image(const AssetImage(kCabinLanternOff)), findsOneWidget);
    // шафа із задньою стінкою закриває і віконце, і ліхтар
    await tester.pumpWidget(scene(DateTime(2027, 7, 1, 23), hidden: false));
    expect(find.byType(CabinWindow), findsNothing);
    expect(find.image(const AssetImage(kCabinLantern)), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
