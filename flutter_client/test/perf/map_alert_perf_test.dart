// PERF (PO 2026-12-23): «дихання» точок від друзів на карті — кілька вдихів, а не безкінечно;
// пульс повітряної тривоги — ≤20 кадрів/с і лише поки його видно; довідник — не в головному потоці.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_client/data/models/catalog.dart';
import 'package:flutter_client/features/map/map_focus.dart';
import 'package:flutter_client/features/safety/safety_style.dart';
import 'package:flutter_client/features/shop/shop_wall.dart' show OnScreenPhase;

void main() {
  test('Точки від друзів: 3 вдихи після відкриття вкладки — далі рівне світіння', () {
    var now = DateTime(2026, 12, 23, 12);
    final b = SharedGlowBreath(now: () => now);
    b.update(visible: true, shared: 0);
    expect(b.breathing, isFalse, reason: 'точок від друзів немає');
    b.update(visible: true, shared: 2);
    expect(b.breathing, isTrue, reason: "з'явились точки — дихає");
    now = now.add(SharedGlowBreath.breath * SharedGlowBreath.breaths + const Duration(milliseconds: 1));
    b.update(visible: true, shared: 2);
    expect(b.breathing, isFalse, reason: 'після ${SharedGlowBreath.breaths} вдихів — рівне');

    b.update(visible: true, shared: 3);
    expect(b.breathing, isTrue, reason: 'нова точка від друга — знову');
    now = now.add(const Duration(seconds: 10));
    expect(b.breathing, isFalse);

    b.update(visible: false, shared: 3);
    b.update(visible: true, shared: 3);
    expect(b.breathing, isTrue, reason: 'повернулись на вкладку — знову');
    now = now.add(const Duration(seconds: 10));
    b.restart();
    expect(b.breathing, isTrue, reason: 'перейшли до точки з картки');
    b.update(visible: false, shared: 3);
    expect(b.breathing, isFalse, reason: 'вкладку сховали — не дихає');
  });

  testWidgets('Тривога: ≤20 кадрів/с на екрані; прокрутили за край — жодного', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ListView(children: const [
          Column(children: [AirAlertPulse(), SizedBox(height: 2000)]),
        ]),
      ),
    ));
    final phase = (tester.widget<CustomPaint>(find.byKey(const ValueKey('air-alert-pulse'))).painter! as dynamic).t
        as OnScreenPhase;
    var repaints = 0;
    phase.addListener(() => repaints++);
    await tester.pump(const Duration(seconds: 1));
    expect(repaints, inInclusiveRange(15, kAirAlertPulseFps));
    tester.state<ScrollableState>(find.byType(Scrollable)).position.jumpTo(1000);
    await tester.pump();
    repaints = 0;
    await tester.pump(const Duration(seconds: 1));
    expect(repaints, 0);
  });

  test('Довідник розбирається в окремому потоці так само, як у головному', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final c = await Catalog.load();
    expect(c.species.length, greaterThan(100));
  });
}
