import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_client/data/models/analysis.dart';
import 'package:flutter_client/data/models/me.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/features/analysis/analysis_result_view.dart';
import 'package:flutter_client/features/forecast/forecast_planshet.dart';
import 'package:flutter_client/features/forecast/forecast_screen.dart';

import 'analysis_days_test.dart' show daysJson;
import 'forecast_test.dart' show areaJson, overview;
import 'profile_test.dart' show FakeMe, registered;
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

  Future<void> pumpForecast(WidgetTester tester, Size size, {double navInset = 88, bool pro = false, String? verdict}) async {
    tester.view.physicalSize = size * 2;
    tester.view.devicePixelRatio = 2;
    // навігаційна панель + жестова смуга — знизу, як у MainNavigationScreen
    tester.view.padding = FakeViewPadding(top: 48 * 2, bottom: navInset * 2);
    addTearDown(tester.view.reset);
    final json = daysJson();
    if (verdict != null) {
      json['days'] = [
        for (final d in (json['days'] as List).cast<Map<String, dynamic>>())
          {
            ...d,
            if (d['weather'] != null) 'weather': {...d['weather'] as Map<String, dynamic>, 'scene': 'cloudy', 'verdict_label': verdict, 'verdict_tone': 'neutral'},
          },
      ];
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(ProviderScope(
      overrides: [
        localStoreProvider.overrideWithValue(MemoryStore()),
        meProvider.overrideWith(() => FakeMe(Me.fromJson({
              ...registered(),
              'is_pro': pro,
              'features': pro ? ['compare_areas', 'weather_maps'] : <String>[],
            }))),
        analysisOverviewProvider.overrideWith((ref) => overview(areas: [{...areaJson(withResult: true), 'last_result': daysJson()}])),
      ],
      child: const MaterialApp(home: ForecastScreen()),
    ));
    await tester.pump();
    await tester.pump();
  }

  testWidgets('Верх вкладки: «Прогноз» на папері біля затискача, «Поділитися» й ⟳ — біля днів', (tester) async {
    await pumpForecast(tester, phone);
    expect(find.byType(AppBar), findsNothing);
    final title = tester.getRect(find.byKey(const ValueKey('forecast-title')));
    expect(title.height, ForecastTitleRow.height);
    // заголовок — перший рядок самого аркуша (у SliverList паперу), а не смуга над ним
    expect(find.ancestor(of: find.byKey(const ValueKey('forecast-title')), matching: find.byType(PlanshetSliver)), findsOneWidget);
    // ліворуч від затискача, не під ним
    final text = tester.getRect(find.descendant(of: find.byKey(const ValueKey('forecast-title')), matching: find.text('Прогноз')));
    expect(text.right, lessThan(phone.width / 2 - kPlanshetClipSize.width / 2 + 1));
    final strip = tester.getRect(find.byType(AnalysisDayStrip));
    for (final k in ['reanalyze', 'share-forecast']) {
      final r = tester.getRect(find.byKey(ValueKey(k)));
      expect(r.left, greaterThanOrEqualTo(strip.right - 56), reason: k);
      expect(r.center.dy, inInclusiveRange(strip.top, strip.bottom), reason: k);
    }
    // ділянки — одразу під затискачем; дні — над запискою, записка — над мапою
    expect(tester.getRect(find.byKey(const ValueKey('slot-1'))).top - title.top, lessThanOrEqualTo(ForecastTitleRow.height + 4));
    // плитки днів — 90 dp; стовпчик ⟳ + «Поділитися» (дві цілі по 48 dp) — трохи вищий
    expect(tester.getRect(find.byKey(const ValueKey('day-2026-11-11'))).height, lessThanOrEqualTo(kDayStripHeight));
    expect(strip.height, lessThanOrEqualTo(96));
    final note = tester.getRect(find.byKey(const ValueKey('weather-card')));
    expect(strip.bottom, lessThanOrEqualTo(note.top));
    expect(note.bottom, lessThanOrEqualTo(tester.getRect(find.byKey(const ValueKey('map-frame'))).top));
  });

  // Рішення власника 2026-12-31: мапа ділянки завжди на всю ширину аркуша. Раніше вона зменшувалась, щоб
  // уміститися над навігаційною панеллю, і від довгої поради чи кнопок над нею ставала дрібною.
  testWidgets('Мапа — на всю ширину аркуша на будь-якому телефоні, з Pro і з довгою порадою', (tester) async {
    for (final size in const [Size(360, 640), Size(360, 780), Size(393, 852), Size(411, 917), Size(430, 932)]) {
      for (final pro in [false, true]) {
        final why = '$size, Pro: $pro';
        await pumpForecast(tester, size, pro: pro, verdict: 'Холодно — ростуть лише зимові гриби (зимовий опеньок)');
        expect(find.byKey(const ValueKey('forecast-compare')), pro ? findsOneWidget : findsNothing, reason: why);
        final map = tester.getRect(find.byKey(const ValueKey('map-frame'), skipOffstage: false));
        expect(map.width, closeTo(size.width - 2 * (kPlanshetMargin + 14), 1), reason: why);
        expect(map.width, closeTo(map.height, 1), reason: why);
        expect(tester.takeException(), isNull, reason: why);
      }
    }
  });

  testWidgets('Мапу, нижчу за екран, можна прогорнути до «По днях» над навігаційною панеллю', (tester) async {
    await pumpForecast(tester, const Size(360, 780), verdict: 'Холодно — ростуть лише зимові гриби (зимовий опеньок)');
    final play = find.byKey(const ValueKey('play-days'), skipOffstage: false);
    await tester.drag(find.byType(CustomScrollView).first, const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(tester.getRect(play).bottom, lessThanOrEqualTo(780 - 88));
    expect(play.hitTestable(), findsOneWidget);
  });

  testWidgets('Планшет: рамка — за розміром мапи, по центру, а не на весь екран', (tester) async {
    await pumpForecast(tester, const Size(800, 1280));
    final map = tester.getRect(find.byKey(const ValueKey('map-frame'), skipOffstage: false));
    expect(map.width, closeTo(462, 1));
    expect(map.width, closeTo(map.height, 1));
    expect(map.center.dx, closeTo(400, 1));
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
