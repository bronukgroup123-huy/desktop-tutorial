import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_client/features/analysis/mushroom_stickers.dart';
import 'package:flutter_client/features/analysis/weather_scene.dart';
import 'package:flutter_client/features/shop/shop_wall.dart' show OnScreenPhase;

/// Швидкість вкладки «Прогноз» (PO 2026-12-23): сцена погоди й гриби на мінікарті просять кадри
/// не частіше 30/с, лише поки їх видно, а гриби — лише кілька циклів.
void main() {
  OnScreenPhase scenePhase(WidgetTester tester, String kind) {
    final paint = tester.widget<CustomPaint>(find.byKey(ValueKey('weather-scene-$kind')));
    return (paint.painter! as WeatherScenePainter).t as OnScreenPhase;
  }

  Widget list({bool reduce = false, bool tickers = true}) => MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(size: const Size(800, 600), disableAnimations: reduce),
          child: TickerMode(
            enabled: tickers,
            child: Scaffold(
              // сцена в довгому блоці: блок ще на екрані, а сама сцена вже за краєм
              body: ListView(
                children: const [
                  Column(children: [WeatherScene(kind: WeatherSceneKind.rain, height: 104), SizedBox(height: 2000)]),
                ],
              ),
            ),
          ),
        ),
      );

  testWidgets('Сцена погоди: ≤30 кадрів/с на екрані; прокрутили за край — жодного', (tester) async {
    await tester.pumpWidget(list());
    final phase = scenePhase(tester, 'rain');
    var repaints = 0;
    phase.addListener(() => repaints++);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(repaints, inInclusiveRange(25, kWeatherSceneFps), reason: 'за секунду — не більше $kWeatherSceneFps кадрів');
    expect(weatherSceneClock.isRunning, isTrue);

    tester.state<ScrollableState>(find.byType(Scrollable)).position.jumpTo(1000);
    await tester.pump();
    repaints = 0;
    await tester.pump(const Duration(seconds: 1));
    expect(repaints, 0, reason: 'сцену не видно — не перемальовуємо');

    tester.state<ScrollableState>(find.byType(Scrollable)).position.jumpTo(0);
    await tester.pump();
    // ListView міг перебудувати сцену — беремо її фазу наново
    final again = scenePhase(tester, 'rain');
    var after = 0;
    again.addListener(() => after++);
    await tester.pump(const Duration(milliseconds: 200));
    expect(after, greaterThan(0), reason: 'повернулись — знову рухається');
  });

  testWidgets('Сцена погоди: інша вкладка чи «менше анімацій» — годинник стоїть', (tester) async {
    await tester.pumpWidget(list(tickers: false));
    await tester.pump(const Duration(seconds: 1));
    expect(weatherSceneClock.isRunning, isFalse);
    expect(tester.binding.hasScheduledFrame, isFalse);

    await tester.pumpWidget(list(reduce: true));
    await tester.pump(const Duration(seconds: 1));
    expect(weatherSceneClock.isRunning, isFalse);
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(scenePhase(tester, 'rain').value, 0.3, reason: 'нерухома поза');
  });

  testWidgets('Поверх відкрили інший екран зі своєю анімацією: прихована сцена стоїть, видима рухається, далі — знову', (tester) async {
    await tester.pumpWidget(list());
    final under = scenePhase(tester, 'rain');
    showDialog<void>(
      context: tester.element(find.byType(ListView)),
      builder: (_) => const Center(child: SizedBox(width: 300, child: WeatherScene(kind: WeatherSceneKind.sunny))),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    var hidden = 0, visible = 0;
    under.addListener(() => hidden++);
    scenePhase(tester, 'sunny').addListener(() => visible++);
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect([hidden, visible > 0], [0, true]);

    Navigator.of(tester.element(find.byType(ListView)), rootNavigator: true).pop();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 200));
    expect(hidden, greaterThan(0), reason: 'гриб не завмирає, щойно його знову видно');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Сцена погоди: нерухомі шари (небо, дерева, земля) не залежать від годинника', (tester) async {
    await tester.pumpWidget(list());
    final layers = tester
        .widgetList<CustomPaint>(find.descendant(of: find.byType(WeatherScene), matching: find.byType(CustomPaint)))
        .where((p) => p.painter is WeatherScenePainter)
        .toList();
    expect(layers, hasLength(4));
    final still = layers.where((p) => p.isComplex && !p.willChange).toList();
    expect(still, hasLength(2), reason: 'тло й передній план — кешуються');
    for (final p in layers) {
      expect(find.ancestor(of: find.byWidget(p), matching: find.byType(RepaintBoundary)), findsWidgets);
    }
  });

  testWidgets('Гриб на мінікарті: кілька підстрибів — і спокій; новий рівень — знову', (tester) async {
    const peak = StickerSpecies(
      type: 'boletus_edulis', name: 'Білий гриб', level: 'peak', levelLabel: 'Пік',
      color: Color(0xff22c55e), whenLabel: '',
    );
    const high = StickerSpecies(
      type: 'boletus_edulis', name: 'Білий гриб', level: 'high', levelLabel: 'Висока',
      color: Color(0xff22c55e), whenLabel: '',
    );
    Widget app(StickerSpecies s) => MaterialApp(home: Scaffold(body: Center(child: MushroomSticker(species: s))));
    OnScreenPhase phase() => tester
        .widget<AnimatedBuilder>(find.descendant(of: find.byType(MushroomSticker), matching: find.byType(AnimatedBuilder)))
        .listenable as OnScreenPhase;

    await tester.pumpWidget(app(peak));
    await tester.pump(const Duration(milliseconds: 500));
    expect(phase().done, isFalse);
    expect(phase().value, greaterThan(0));
    await tester.pump(const Duration(seconds: 6));
    expect(phase().done, isTrue, reason: 'після 4 циклів — стоїть');
    var repaints = 0;
    phase().addListener(() => repaints++);
    await tester.pump(const Duration(seconds: 1));
    expect(repaints, 0);

    await tester.pumpWidget(app(high));
    await tester.pump(const Duration(milliseconds: 300));
    expect(phase().done, isFalse, reason: 'новий рівень — знову підстрибує');
    expect(repaints, greaterThan(0));
  });
}
