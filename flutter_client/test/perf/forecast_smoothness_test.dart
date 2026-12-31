// «Прогноз» гортався гірше з анімацією, ніж без неї, і був важкий навіть без анімації (власник, 2026-12-31).
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_client/core/hollow_decoration.dart';
import 'package:flutter_client/data/models/me.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/features/analysis/analysis_result_view.dart' show AnalysisDayStrip;
import 'package:flutter_client/features/analysis/mushroom_stickers.dart';
import 'package:flutter_client/features/analysis/weather_scene.dart';
import 'package:flutter_client/features/forecast/forecast_planshet.dart';
import 'package:flutter_client/features/forecast/forecast_screen.dart';
import 'package:flutter_client/features/shop/shop_wall.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../analysis_days_test.dart' show daysJson;
import '../forecast_test.dart' show areaJson, overview;
import '../profile_test.dart' show FakeMe, registered;
import '../support/memory_store.dart';

void main() {
  Future<void> pumpForecast(WidgetTester tester) async {
    tester.view.physicalSize = const Size(412, 915) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final json = daysJson();
    json['days'] = [
      for (final d in (json['days'] as List).cast<Map<String, dynamic>>())
        {...d, if (d['weather'] != null) 'weather': {...d['weather'] as Map<String, dynamic>, 'scene': 'rain', 'scene_label': 'Дощ'}},
    ];
    await tester.pumpWidget(ProviderScope(
      overrides: [
        localStoreProvider.overrideWithValue(MemoryStore()),
        meProvider.overrideWith(() => FakeMe(Me.fromJson(registered()))),
        analysisOverviewProvider.overrideWith((ref) => overview(areas: [{...areaJson(withResult: true), 'last_result': json}])),
      ],
      child: const MaterialApp(home: ForecastScreen()),
    ));
    await tester.pump();
    await tester.pump();
  }

  /// Скільки разів за [frames] кадрів перемалювались анімовані малюнки.
  Future<int> animatedPaints(WidgetTester tester, int frames, void Function(int i)? step) async {
    var n = 0;
    debugOnProfilePaint = (r) {
      if (r is RenderCustomPaint && r.painter is WeatherScenePainter) n++;
    };
    for (var i = 0; i < frames; i++) {
      step?.call(i);
      await tester.pump(const Duration(microseconds: 16667));
    }
    debugOnProfilePaint = null;
    return n;
  }

  testWidgets('Гортання аркуша й смужки днів: сцена погоди завмирає, потім сама рухається далі', (tester) async {
    await pumpForecast(tester);
    expect(await animatedPaints(tester, 60, null), greaterThan(40), reason: 'у спокої — рухається');

    final sheet = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
    expect(await animatedPaints(tester, 60, (i) => sheet.jumpTo(i.toDouble())), 0, reason: 'гортають аркуш');
    expect(await animatedPaints(tester, 60, null), greaterThan(30), reason: 'відпустили — знову рухається');

    final days = tester
        .state<ScrollableState>(find.descendant(of: find.byType(AnalysisDayStrip), matching: find.byType(Scrollable)).first)
        .position;
    expect(days.maxScrollExtent, greaterThan(0));
    expect(
      await animatedPaints(tester, 40, (i) => days.jumpTo((i % 20) / 20 * days.maxScrollExtent)),
      0,
      reason: 'гортають дні',
    );
    expect(weatherSceneClock.isRunning, isTrue);
    await tester.pumpWidget(const SizedBox());
    expect(weatherSceneClock.isRunning, isFalse);
  });

  testWidgets('Гриби на мінікарті й сцена погоди — у тих самих кадрах, а не врізнобій', (tester) async {
    expect(identical(stickerClock, weatherSceneClock), isTrue);
  });

  testWidgets('hold(): час стоїть і йде далі з того самого місця; не застрягає', (tester) async {
    final c = FrameClock(30)..attach();
    try {
      await tester.pump(const Duration(seconds: 1));
      final at = c.value;
      c.hold();
      await tester.pump(const Duration(milliseconds: 100));
      expect(c.value, at);
      await tester.pump(const Duration(seconds: 1));
      expect(c.value, greaterThan(at + 0.8));
      expect(c.value, lessThan(at + 1.05), reason: 'без стрибка вперед');
    } finally {
      c.detach();
      c.dispose();
    }
  });

  testWidgets('Смуги HollowDecoration: разом укривають край, не перекриваються, малий розмір — цілком', (tester) async {
    const rect = Rect.fromLTWH(10, 20, 200, 300);
    final s = HollowDecoration.strips(rect, 7, 30);
    final area = s.fold(0.0, (a, r) => a + r.width * r.height);
    expect(area, closeTo(260.0 * 360 - 186 * 286, 1e-6));
    for (var i = 0; i < s.length; i++) {
      for (var j = i + 1; j < s.length; j++) {
        final x = s[i].intersect(s[j]);
        expect(x.width <= 0 || x.height <= 0, isTrue, reason: '$i/$j');
      }
    }
    expect(HollowDecoration.strips(const Rect.fromLTWH(0, 0, 10, 10), 7, 5), hasLength(1));
  });

  Future<Uint8List> pixels(WidgetTester tester, Widget child) async {
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      home: ColoredBox(color: kForecastBgFill, child: Padding(padding: const EdgeInsets.fromLTRB(30.3, 40.7, 30.3, 50), child: child)),
    ));
    await tester.runAsync(() => precacheImage(const AssetImage('assets/textures/oak_plank.webp'), tester.element(find.byType(ColoredBox).first)));
    await tester.pump();
    late Uint8List out;
    await tester.runAsync(() async {
      final img = await (tester.binding.renderViews.first.debugLayer! as OffsetLayer).toImage(Offset.zero & tester.view.physicalSize);
      out = (await img.toByteData(format: ui.ImageByteFormat.rawRgba))!.buffer.asUint8List();
      img.dispose();
    });
    return out;
  }

  /// Частка значень кольору, що помітно (більш ніж на 1 з 255) відрізняються.
  double differs(Uint8List a, Uint8List b) {
    expect(a.length, b.length);
    var n = 0;
    for (var i = 0; i < a.length; i++) {
      if ((a[i] - b[i]).abs() > 1) n++;
    }
    return n / a.length;
  }

  testWidgets('Папір і дубова рамка — ті самі пікселі, що й раніше', (tester) async {
    tester.view.physicalSize = const Size(412, 500) * 2.625;
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);

    // як було: одна BoxDecoration із суцільною тінню під папером
    final paperBefore = BoxDecoration(
      borderRadius: kPlanshetPaperFill.borderRadius,
      border: kPlanshetPaperFill.border,
      gradient: kPlanshetPaperFill.gradient,
      boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 14, offset: Offset(0, 6))],
    );
    final a = await pixels(tester, DecoratedBox(decoration: paperBefore, child: const SizedBox.expand()));
    final b = await pixels(tester, const DecoratedBox(decoration: kPlanshetPaperDecoration, child: SizedBox.expand()));
    expect(differs(a, b), 0);

    const map = ClipRRect(
      borderRadius: BorderRadius.all(Radius.circular(16)),
      child: ColoredBox(color: Color(0xffdcedc8), child: SizedBox.expand()),
    );
    final f = await pixels(tester, const WoodFrame(child: map));
    final frame = tester.widget<Container>(find.byKey(const ValueKey('map-frame')));
    final hollow = (frame.decoration! as HollowDecoration).decoration;
    final e = await pixels(
      tester,
      Container(
        decoration: BoxDecoration(
          color: hollow.color,
          image: const DecorationImage(
            image: AssetImage('assets/textures/oak_plank.webp'),
            fit: BoxFit.cover,
            colorFilter: ColorFilter.mode(Color(0x33000000), BlendMode.darken),
          ),
          borderRadius: hollow.borderRadius,
          border: hollow.border,
          boxShadow: hollow.boxShadow,
        ),
        padding: frame.padding,
        child: frame.child,
      ),
    );
    // на Impeller кілька десятків точок згладжених країв дошки з 1,4 млн можуть різнитися
    expect(differs(e, f), lessThan(0.0001));
  });
}
