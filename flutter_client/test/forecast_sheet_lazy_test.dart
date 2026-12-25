import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_client/data/models/analysis.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/features/analysis/analysis_result_view.dart';
import 'package:flutter_client/features/forecast/forecast_planshet.dart';
import 'package:flutter_client/features/forecast/forecast_screen.dart';

import 'analysis_days_test.dart' show daysJson;
import 'forecast_test.dart' show areaJson, overview;
import 'support/memory_store.dart';

/// Аркуш «Прогнозу» з окремих блоків (PO 2026-12-24: гортання й відкриття гальмували): будуються
/// лише видимі блоки, під час гортання вони не перемальовуються, а збудовані — не губляться.
void main() {
  const phone = Size(412, 915);

  Future<void> setPhone(WidgetTester tester) async {
    tester.view.physicalSize = phone * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
  }

  testWidgets('Відкриття: будуються лише блоки на екрані; гортання не перемальовує вміст', (tester) async {
    await setPhone(tester);
    final builds = <int, int>{};
    final paints = <int, int>{};
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: CustomScrollView(slivers: [
          PlanshetSliver(children: [
            for (var i = 0; i < 40; i++)
              Builder(builder: (context) {
                builds.update(i, (n) => n + 1, ifAbsent: () => 1);
                return SizedBox(height: 200, child: CustomPaint(painter: _CountPaint(() => paints.update(i, (n) => n + 1, ifAbsent: () => 1))));
              }),
          ]),
        ]),
      ),
    ));
    // екран 915 + запас прокрутки — кілька блоків, а не всі 40
    expect(builds.length, lessThanOrEqualTo(8), reason: 'збудовано ${builds.length} з 40 блоків');
    expect(paints.length, lessThanOrEqualTo(6), reason: 'намальовано ${paints.length} з 40 блоків');

    final first = Map.of(paints);
    final position = tester.state<ScrollableState>(find.byType(Scrollable)).position;
    for (var i = 1; i <= 5; i++) {
      position.jumpTo(i * 20.0);
      await tester.pump();
    }
    for (final i in first.keys) {
      expect(paints[i], first[i], reason: 'блок $i не перемальовується, коли аркуш лише зсувається');
    }

    // до кінця й назад: перші блоки не будуються наново
    position.jumpTo(position.maxScrollExtent);
    await tester.pump();
    position.jumpTo(0);
    await tester.pump();
    expect(builds[0], 1, reason: 'збудований блок зберігся');
  });

  testWidgets('Купки моху — лише вздовж аркуша, не нижче за нього', (tester) async {
    final tufts = PlanshetEdgeDecoration.tuftsFor(3000).toList();
    expect(tufts, isNotEmpty);
    expect(tufts.every((t) => t.top < 3000 - 24), isTrue);
    expect(tufts.where((t) => t.left), isNotEmpty);
    expect(tufts.where((t) => !t.left), isNotEmpty);
    expect(PlanshetEdgeDecoration.tuftsFor(100), isEmpty, reason: 'на дуже короткому аркуші — без купок збоку');
  });

  testWidgets('Записка з погодою — перед мапою, «фото» погоди ≈половина записки, до правого краю', (tester) async {
    await setPhone(tester);
    final j = daysJson();
    final days = [
      for (final d in (j['days'] as List).cast<Map<String, dynamic>>())
        <String, dynamic>{
          ...d,
          'weather': <String, dynamic>{...(d['weather'] as Map), 'scene': 'rain', 'scene_label': 'Дощ'},
        },
    ];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AnalysisResultView(
          result: AnalysisResult.fromJson({...j, 'days': days}),
          miniMapBuilder: (_) => const SizedBox(height: 300),
        ),
      ),
    ));
    final note = tester.getRect(find.byKey(const ValueKey('weather-card')));
    final map = tester.getRect(find.byKey(const ValueKey('map-frame')));
    expect(note.bottom, lessThan(map.top), reason: 'записка — над мапою');
    final photo = tester.getSize(find.byKey(const ValueKey('weather-photo')));
    expect(photo.width, greaterThan(note.width * 0.48));
    expect(photo.width, lessThan(note.width * 0.6));
    expect(tester.getSize(find.byKey(const ValueKey('weather-scene-rain'))).height, greaterThan(135));
    // праворуч — без порожнього поля: «фото» доходить до краю записки
    expect(tester.getRect(find.byKey(const ValueKey('weather-photo'))).right, greaterThanOrEqualTo(note.right - 3));
  });

  testWidgets('Верх вкладки: «Прогноз» і «Поділитися» обабіч затискача, без окремої смуги', (tester) async {
    await setPhone(tester);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        localStoreProvider.overrideWithValue(MemoryStore()),
        analysisOverviewProvider.overrideWith((ref) => overview(areas: [{...areaJson(withResult: true), 'last_result': daysJson()}])),
      ],
      child: const MaterialApp(home: ForecastScreen()),
    ));
    await tester.pump();
    expect(find.byType(AppBar), findsNothing);
    final title = tester.getRect(find.byKey(const ValueKey('forecast-title')));
    expect(title.height, ForecastTitleRow.height);
    expect(find.byKey(const ValueKey('share-forecast')), findsOneWidget);
    // ділянки починаються одразу під затискачем — не нижче ніж 90 dp від верху
    expect(tester.getRect(find.byKey(const ValueKey('slot-1'))).top, lessThan(90));
  });
}

class _CountPaint extends CustomPainter {
  _CountPaint(this.onPaint);

  final VoidCallback onPaint;

  @override
  void paint(Canvas canvas, Size size) => onPaint();

  @override
  bool shouldRepaint(_CountPaint old) => false;
}
