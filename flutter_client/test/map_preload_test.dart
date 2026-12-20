// PO 2026-12-20: «Зроби так, щоб карта запускалась заздалегідь».
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_client/features/map/map_preload.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const map = Text('map', textDirection: TextDirection.ltr);
  Widget hidden(Widget child) => TickerMode(enabled: false, child: child);

  setUp(() => mapPreloadEnabled = true);
  tearDown(() => mapPreloadEnabled = false);

  testWidgets('вкладка поза екраном — карта стартує у фоні через 2 с', (tester) async {
    await tester.pumpWidget(hidden(const MapPreloadGate(child: map)));
    expect(find.text('map', skipOffstage: false), findsNothing);
    await tester.pump(kMapPreloadDelay - const Duration(milliseconds: 100));
    expect(find.text('map', skipOffstage: false), findsNothing, reason: 'перший екран встигає намалюватись');
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('map', skipOffstage: false), findsOneWidget);
  });

  testWidgets('відкрили «Карту» раніше — карта одразу', (tester) async {
    await tester.pumpWidget(hidden(const MapPreloadGate(child: map)));
    await tester.pumpWidget(const TickerMode(enabled: true, child: MapPreloadGate(child: map)));
    expect(find.text('map'), findsOneWidget);
    await tester.pump(kMapPreloadDelay); // таймер нічого не ламає
    expect(find.text('map'), findsOneWidget);
  });

  testWidgets('без попереднього запуску (тести) — лише коли вкладку відкрито', (tester) async {
    mapPreloadEnabled = false;
    await tester.pumpWidget(hidden(const MapPreloadGate(child: map)));
    await tester.pump(kMapPreloadDelay * 2);
    expect(find.text('map', skipOffstage: false), findsNothing);
  });

  test('гілка «Карта» в маршрутах застосунку — з preload і за воротами', () {
    final src = File('lib/main.dart').readAsStringSync().replaceAll(RegExp(r'\s+'), ' ');
    expect(src, contains('StatefulShellBranch( preload: true, routes: [GoRoute(path: Routes.map, builder: (c, s) => const MapPreloadGate(child: MapScreen()))]'));
  });
}
