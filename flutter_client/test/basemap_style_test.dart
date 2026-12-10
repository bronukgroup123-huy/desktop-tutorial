import 'dart:convert';
import 'dart:typed_data';
import 'dart:math' as math;
import 'dart:ui' show Color, Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as image;
import 'package:latlong2/latlong.dart';

import 'package:flutter_client/data/models/geo.dart';
import 'package:flutter_client/features/map/basemap_style.dart';
import 'package:flutter_client/features/map/map_backdrop.dart';
import 'package:flutter_client/features/map/region_camera.dart';
import 'package:flutter_client/features/picks/mushroom_marker.dart';

void main() {
  final region = [
    const GeoPolygon(outer: [LatLng(49, 23), LatLng(49, 25), LatLng(50.5, 25), LatLng(50.5, 23), LatLng(49, 23)]),
  ];
  final style = offlineMapStyle(pmtilesPath: '/data/maps/basemap-lvivska.pmtiles', glyphsDir: '/data/glyphs', region: region);
  final layers = (style['layers'] as List).cast<Map<String, dynamic>>();
  Map<String, dynamic> layer(String id) => layers.firstWhere((l) => l['id'] == id);
  int index(String id) => layers.indexWhere((l) => l['id'] == id);

  test('офлайн карта MapLibre: дані й шрифт — з телефона (без інтернету)', () {
    expect((style['sources'] as Map)[basemapSource]['url'], 'pmtiles://file:///data/maps/basemap-lvivska.pmtiles');
    expect(style['glyphs'], 'file:///data/glyphs/{fontstack}/{range}.pbf');
    expect(jsonEncode(style).contains('http'), isFalse);
  });

  test('підписи: українська назва (name:uk, інакше name), один шрифт і оформлення', () {
    final labels = layers.where((l) => l['type'] == 'symbol' && l['source'] == basemapSource).toList();
    expect(labels, isNotEmpty);
    expect(jsonEncode(basemapLayers()).contains('name_en'), isFalse);
    for (final l in labels) {
      final layout = l['layout'] as Map;
      expect(layout['text-field'], [
        'coalesce',
        ['get', 'name:uk'],
        ['get', 'name'],
      ]);
      expect(layout['text-font'], [glyphFontStack]);
      expect((l['paint'] as Map)['text-halo-color'], '#ffffff');
    }
  });

  test('підписи за масштабом: міста раніше за села, річки — з z11, струмки й вулиці — з z14', () {
    expect(layer('label_city')['minzoom'], 6);
    expect(layer('label_town')['minzoom'], 9);
    expect(layer('label_village')['minzoom'], 11);
    expect(layer('label_hamlet')['minzoom'], 13);
    expect(layer('label_river')['minzoom'], 11);
    expect(layer('label_stream')['minzoom'], 14);
    expect(layer('label_road')['minzoom'], 14);
  });

  test('ліси: наш шар forests з кольором типу — під дорогами й підписами; лісів OSM немає', () {
    expect(layers.where((l) => jsonEncode(l['filter'] ?? []).contains('wood')), isEmpty);
    expect((layer('forests')['paint'] as Map)['fill-color'], ['coalesce', ['get', 'type_color'], '#b0bec5']);
    expect(index('forests'), lessThan(index('road_primary')));
    expect(index('forests'), lessThan(index('label_village')));
  });

  test('шари застосунку — поверх карти; маска «поза областю» з діркою на місці області', () {
    expect(index(regionBorderHaloLayer), greaterThan(index('label_city')));
    expect(index(MapLayers.picks), layers.length - 1, reason: 'тук-туки — найвище');
    final mask = (style['sources'] as Map)['app_mask']['data'] as Map;
    final rings = (mask['geometry'] as Map)['coordinates'] as List;
    expect(rings.length, 2);
    expect((rings[1] as List).first, [23.0, 49.0]);
    for (final id in [MapSources.areas, MapSources.analysis, MapSources.picks, MapSources.forestPin]) {
      expect((style['sources'] as Map)[id]['type'], 'geojson');
    }
  });

  test('лісовий фон має видимий шавлієвий fallback без зміни шарів карти', () {
    final maskPaint = layer('app_mask')['paint'] as Map;
    expect(maskPaint['fill-color'], '#e4ead9');
    expect(maskPaint['fill-opacity'], 0.92);
    expect(index('app_mask'), lessThan(index(regionBorderHaloLayer)));
    expect(index(regionBorderHaloLayer), lessThan(index(regionBorderLayer)));
  });

  test('фон — під даними карти: тло → шавлієва заливка → (полотно) → земля області → дані', () {
    // PO 2026-12-10: один сталий шар фону; map_screen кладе полотно під «землю» області.
    expect(index('background'), 0);
    expect(index('app_mask'), 1);
    expect(index(regionGroundLayer), 2);
    expect(index(regionGroundLayer), lessThan(index('landcover_fields')));
    expect((layer('background')['paint'] as Map)['background-color'], '#f3f1ec');
    expect((layer(regionGroundLayer)['paint'] as Map)['fill-color'], '#f3f1ec',
        reason: 'всередині області — те саме світле тло, що й раніше');
    final ground = (style['sources'] as Map)[regionGroundSource]['data'] as Map;
    final polygons = (ground['geometry'] as Map)['coordinates'] as List;
    expect(polygons.length, 1);
    expect(((polygons.first as List).first as List).first, [23.0, 49.0]);
    expect(layers.where((l) => (l['paint'] as Map?)?.containsKey('fill-pattern') ?? false), isEmpty,
        reason: 'fill-pattern перемикається на кожному цілому масштабі — «кілька шарів» при наближенні');
  });

  group('фон-полотно, прив\'язане до землі', () {
    const bounds = GeoBounds(southWest: LatLng(49.58, 27.19), northEast: LatLng(51.68, 29.74)); // Житомирська
    const phone = Size(412, 870);
    final l = mapBackdropLayout(bounds, phone);
    double mx(double lon) => (lon + 180) / 360;

    test('покриває область і весь огляд «вся область» у портреті й ландшафті', () {
      expect(l.west, lessThan(mx(27.19)));
      expect(l.east, greaterThan(mx(29.74)));
      for (final size in [phone, const Size(870, 412)]) {
        final fit = fitRegion(bounds, size);
        final view = visibleExtent(fit.center, fit.zoom, size);
        expect(l.west, lessThan(mx(view.southWest.longitude)));
        expect(l.east, greaterThan(mx(view.northEast.longitude)));
        final c = mapBackdropCorners(l);
        expect(c.northWest.latitude, greaterThan(view.northEast.latitude));
        expect(c.southEast.latitude, lessThan(view.southWest.latitude));
      }
    });

    test('малюнок того ж розміру, що й раніше: повтор = 512 логічних px на стартовому огляді', () {
      final zoom = fitRegion(bounds, phone).zoom;
      final pxPerWorld = l.width / (l.east - l.west);
      final repeatScreenPx = l.repeat / pxPerWorld * mapLibreWorldSize * math.pow(2, zoom);
      expect(repeatScreenPx, closeTo(512, 1));
      expect(l.repeat, closeTo(mapBackdropRasterSize, 0.5), reason: 'без масштабування самого малюнка');
      expect(math.max(l.width, l.height), lessThanOrEqualTo(mapBackdropMaxCanvas));
    });

    test('полотно не більше 2048 px навіть для великого огляду', () {
      final big = mapBackdropLayout(bounds, const Size(3000, 200));
      expect(math.max(big.width, big.height), lessThanOrEqualTo(mapBackdropMaxCanvas));
      expect(big.repeat, lessThan(mapBackdropRasterSize));
    });

    testWidgets('полотно — непрозорий PNG розміру розкладу з малюнком фону', (tester) async {
      late MapBackdropImage img;
      await tester.runAsync(() async {
        img = await buildMapBackdropImage(bounds, phone);
      });
      final raster = image.decodePng(img.png)!;
      expect(raster.width, l.width);
      expect(raster.height, l.height);
      final colors = <int>{};
      for (var y = 0; y < raster.height; y += 7) {
        for (var x = 0; x < raster.width; x += 7) {
          final p = raster.getPixel(x, y);
          expect(p.a, 255, reason: 'без прозорих дірок і країв');
          colors.add((p.r.toInt() << 16) | (p.g.toInt() << 8) | p.b.toInt());
        }
      }
      expect(colors.length, greaterThan(8), reason: 'малюнок, а не плаский колір');
    });
  });

  test('кордон області має світлий halo і товсту темно-зелену лінію', () {
    final halo = layer(regionBorderHaloLayer)['paint'] as Map;
    final border = layer(regionBorderLayer)['paint'] as Map;
    expect(halo['line-color'], '#f3f1ec');
    expect(halo['line-width'], 6);
    expect(border['line-color'], '#14532d');
    expect(border['line-width'], 3.25);
    expect(halo['line-width'] as num, greaterThan(border['line-width'] as num));
  });

  testWidgets('лісова карта — компактний повторюваний офлайн-патерн', (tester) async {
    late Uint8List backdrop;
    await tester.runAsync(() async {
      backdrop = await buildMapBackdropPattern();
    });
    expect(backdrop.sublist(1, 4), 'PNG'.codeUnits);
    expect(backdrop.lengthInBytes, lessThan(32 * 1024));
    final raster = image.decodePng(backdrop)!;
    expect(raster.width, mapBackdropRasterSize);
    expect(raster.height, mapBackdropRasterSize);
    expect(mapBackdropRasterSize & (mapBackdropRasterSize - 1), 0,
        reason: 'MapLibre fill-pattern вимагає степінь двійки');
    expect(mapBackdropPixelRatio, 0.5);
    expect(mapBackdropRasterSize / mapBackdropPixelRatio, 512,
        reason: 'оптимізація не повинна зробити повтор патерна помітно дрібнішим');
    expect(mapBackdropRasterSize * mapBackdropRasterSize * 4, lessThanOrEqualTo(256 * 1024),
        reason: 'декоративний фон не повинен займати понад 256 KiB декодованої RGBA-памʼяті');
    expect(mapBackdropOpacity, 1,
        reason: 'ієрархію задає спільна палітра, а не білий напівпрозорий серпанок');
    final colors = <int>{};
    for (var y = 0; y < raster.height; y += 16) {
      for (var x = 0; x < raster.width; x += 16) {
        final pixel = raster.getPixel(x, y);
        colors.add((pixel.r.toInt() << 24) |
            (pixel.g.toInt() << 16) |
            (pixel.b.toInt() << 8) |
            pixel.a.toInt());
      }
    }
    expect(colors.length, greaterThan(8),
        reason: 'патерн не повинен перетворитися на плаский колір');
    expect(raster.getPixel(0, 0).a, 255);

    const basemapPalette = <int>{
      0x6f9275, 0x8aa98f, 0x8cb58b, 0x9ed7a2, 0xa2d5a6, 0xa3c7df,
      0xa88f73, 0xa9cbe0, 0xaddac8, 0xaddbd7, 0xb4dabb, 0xb6b0a8,
      0xc3dcbb, 0xc5dce8, 0xc8d8c2, 0xc8e3ad, 0xd4dfce, 0xd6cfc4,
      0xd9e8c5, 0xdfe7d8, 0xe2ebe3, 0xe7e3dd, 0xe9a95e, 0xeef0e2,
      0xefc57c, 0xf3dca3, 0xf3f1ec,
    };
    final actualPalette = <int>{
      for (final pixel in raster)
        (pixel.r.toInt() << 16) | (pixel.g.toInt() << 8) | pixel.b.toInt(),
    };
    expect(actualPalette.difference(basemapPalette), isEmpty,
        reason: 'фон має використовувати лише палітру функціональної карти');
  });

  testWidgets('декоративний фон має воду, ліс і теплі природні акценти', (tester) async {
    late Uint8List backdrop;
    await tester.runAsync(() async {
      backdrop = await buildMapBackdropPattern();
    });
    final raster = image.decodePng(backdrop)!;
    var waterPixels = 0;
    var forestPixels = 0;
    var warmAccentPixels = 0;
    for (final pixel in raster) {
      final r = pixel.r.toInt();
      final g = pixel.g.toInt();
      final b = pixel.b.toInt();
      if (b > r + 8 && g > r + 8 && b >= g - 15) waterPixels++;
      if (g >= r - 5 && g > b + 15 && g < 190) forestPixels++;
      if (r > g + 18 && g > b && r > 125) warmAccentPixels++;
    }
    expect(waterPixels, greaterThan(1500));
    expect(forestPixels, greaterThan(5000));
    expect(warmAccentPixels, greaterThan(60));
  });

  testWidgets('маркер тук-тука картинкою для карти — PNG (публічний і приватний)', (tester) async {
    await tester.runAsync(() async {
      for (final private in [false, true]) {
        final png = await mushroomMarkerPng(color: const Color(0xFF4CAF50), isPrivate: private);
        expect(png.sublist(1, 4), 'PNG'.codeUnits);
      }
    });
  });
}
