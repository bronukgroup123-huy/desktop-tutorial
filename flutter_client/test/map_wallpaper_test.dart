import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as image;
import 'package:latlong2/latlong.dart';
import 'package:sensors_plus/sensors_plus.dart';

import 'package:flutter_client/data/models/geo.dart';
import 'package:flutter_client/features/map/basemap_style.dart';
import 'package:flutter_client/features/map/map_wallpaper.dart';

AccelerometerEvent _tilt(double x, double y) => AccelerometerEvent(x, y, 9.8, DateTime(2026));

Offset _translation(WidgetTester tester) {
  final t = tester.widget<Transform>(
    find.descendant(of: find.byType(MapWallpaper), matching: find.byType(Transform)).first,
  );
  final m = t.transform;
  return Offset(m.getTranslation().x, m.getTranslation().y);
}

void main() {
  group('прозора поза областю карта (шпалери)', () {
    final region = [
      const GeoPolygon(outer: [LatLng(49, 23), LatLng(49, 25), LatLng(50.5, 25), LatLng(50.5, 23), LatLng(49, 23)]),
    ];
    List<Map<String, dynamic>> layers(bool transparent) => (offlineMapStyle(
          pmtilesPath: '/p.pmtiles',
          glyphsDir: '/g',
          region: region,
          transparentOutside: transparent,
        )['layers'] as List)
            .cast<Map<String, dynamic>>();

    test('без тла й шавлієвої заливки; «земля» області й межа лишаються', () {
      final ids = layers(true).map((l) => l['id']).toList();
      expect(ids, isNot(contains('background')));
      expect(ids, isNot(contains('app_mask')));
      expect(ids.take(2), [regionShadowLayerId, regionGroundLayer], reason: 'тінь → «земля» → дані карти');
      final shadow = layers(true).first;
      expect(shadow['source'], regionGroundSource);
      expect((shadow['paint'] as Map)['line-blur'], greaterThan(0));
      expect(ids, containsAll([regionBorderLayer, regionBorderHaloLayer]));
    });

    test('за замовчуванням (інші карти, iOS) — як раніше', () {
      final ids = layers(false).map((l) => l['id']).toList();
      expect(ids.take(3), ['background', 'app_mask', regionGroundLayer]);
      expect(ids, isNot(contains(regionShadowLayerId)));
    });
  });

  test('картинка шпалер — у ресурсах, WebP, вертикальна і не дрібна', () {
    expect(File('pubspec.yaml').readAsStringSync(), contains('assets/textures/'));
    final bytes = File(mapWallpaperAsset).readAsBytesSync();
    expect(bytes.length, lessThan(800 * 1024));
    final decoded = image.decodeWebP(bytes)!;
    expect(decoded.height, greaterThan(decoded.width));
    expect(decoded.width, greaterThanOrEqualTo(1000));
  });

  group('mapWallpaperShift', () {
    test('у звичному положенні — по центру', () {
      expect(mapWallpaperShift(fast: const Offset(1, 7), rest: const Offset(1, 7)), Offset.zero);
    });
    test('обмежений −1…1 і відгукується на сильний нахил', () {
      final s = mapWallpaperShift(fast: const Offset(9, -9), rest: Offset.zero);
      expect(s, const Offset(1, 1));
      expect(mapWallpaperShift(fast: const Offset(mapWallpaperFullTiltMs2, 0), rest: Offset.zero).dx, 1);
    });
    test('мертва зона: дрібний нахил (≈ до 6°) фон не зсуває (PO 2026-12-17)', () {
      for (final v in [0.3, 0.7, mapWallpaperDeadZoneMs2]) {
        expect(mapWallpaperShift(fast: Offset(v, -v), rest: Offset.zero), Offset.zero, reason: '$v');
      }
    });
    test('за мертвою зоною — м\'який старт, далі росте до повного', () {
      double at(double v) => mapWallpaperShift(fast: Offset(v, 0), rest: Offset.zero).dx;
      expect(at(mapWallpaperDeadZoneMs2 + 0.1), allOf(greaterThan(0), lessThan(0.02)), reason: 'без ривка');
      final mid = (mapWallpaperDeadZoneMs2 + mapWallpaperFullTiltMs2) / 2;
      expect(at(mid), closeTo(0.5, 1e-9));
      expect(at(mid + 0.5), greaterThan(at(mid)));
      expect(at(-mid), closeTo(-0.5, 1e-9), reason: 'в інший бік — симетрично');
    });
  });

  group('MapWallpaper', () {
    Future<StreamController<AccelerometerEvent>> pump(WidgetTester tester, {bool reduceMotion = false}) async {
      final events = StreamController<AccelerometerEvent>.broadcast();
      addTearDown(events.close);
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MediaQuery(
        data: MediaQueryData(size: const Size(400, 800), disableAnimations: reduceMotion),
        child: MapWallpaper(events: events.stream),
      ));
      return events;
    }

    testWidgets('показує картинку з запасом для руху', (tester) async {
      await pump(tester);
      final img = tester.widget<Image>(find.byType(Image));
      expect((img.image as AssetImage).assetName, mapWallpaperAsset);
      expect(img.width, closeTo(400 * (1 + 2 * mapWallpaperMargin), 1e-9));
      expect(img.height, closeTo(800 * (1 + 2 * mapWallpaperMargin), 1e-9));
      expect(_translation(tester), Offset.zero);
    });

    testWidgets('зсувається від нахилу не далі запасу', (tester) async {
      final events = await pump(tester);
      expect(events.hasListener, isTrue);
      events.add(_tilt(0, 0));
      await tester.pump();
      for (var i = 0; i < 10; i++) {
        events.add(_tilt(9, 0));
        await tester.pump();
      }
      final shift = _translation(tester);
      expect(shift.dx, greaterThan(0));
      expect(shift.dx, lessThanOrEqualTo(400 * mapWallpaperMargin + 1e-9));
      expect(shift.dy, 0);
    });

    testWidgets('тремтіння руки й кроки — фон стоїть на місці', (tester) async {
      final events = await pump(tester);
      events.add(_tilt(0, 0));
      await tester.pump();
      for (var i = 0; i < 60; i++) {
        // поштовхи ±0,8 м/с² (крок, тремтіння) навколо звичного положення
        events.add(_tilt(i.isEven ? 0.8 : -0.8, i % 3 == 0 ? 0.6 : -0.4));
        await tester.pump();
      }
      expect(_translation(tester), Offset.zero);
    });

    testWidgets('«зменшити анімацію» — датчик не слухається, фон стоїть', (tester) async {
      final events = await pump(tester, reduceMotion: true);
      expect(events.hasListener, isFalse);
      expect(_translation(tester), Offset.zero);
    });

    testWidgets('застосунок у фоні — датчик вимкнено', (tester) async {
      final events = await pump(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(events.hasListener, isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(events.hasListener, isTrue);
    });
  });

  test('асет доступний через rootBundle', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final data = await rootBundle.load(mapWallpaperAsset);
    expect(data.lengthInBytes, greaterThan(0));
  });
}
