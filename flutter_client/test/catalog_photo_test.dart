import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_client/core/image_decode.dart';
import 'package:flutter_client/features/catalog/catalog_photo.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Архів ustar, як пише tarfile.USTAR_FORMAT у build_app_catalog.py.
Uint8List tar(Map<String, List<int>> files) {
  final out = BytesBuilder();
  files.forEach((name, data) {
    final h = Uint8List(512);
    h.setAll(0, name.codeUnits);
    h.setAll(100, '0000644'.codeUnits);
    h.setAll(124, data.length.toRadixString(8).padLeft(11, '0').codeUnits);
    h.setAll(136, '00000000000'.codeUnits);
    h[156] = 0x30;
    h.setAll(257, 'ustar\x0000'.codeUnits);
    h.setAll(148, List.filled(8, 0x20));
    final sum = h.fold<int>(0, (a, b) => a + b);
    h.setAll(148, '${sum.toRadixString(8).padLeft(6, '0')}\x00 '.codeUnits);
    out.add(h);
    out.add(data);
    out.add(Uint8List((512 - data.length % 512) % 512));
  });
  out.add(Uint8List(1024));
  return out.toBytes();
}

void main() {
  test('Архів фото: мініатюри — thumbs-c.tar (гриб по центру), фото виду — <id>.tar', () {
    expect(CatalogPhotoCache.bundleOf('flammulina_velutipes-0-c.webp'), 'thumbs-c.tar');
    expect(CatalogPhotoCache.bundleOf('flammulina_velutipes-3.webp'), 'flammulina_velutipes.tar');
    expect(CatalogPhotoCache.bundleOf('boletus_edulis-12.webp'), 'boletus_edulis.tar');
  });

  test('Розпаковка tar: імена й вміст, порожні блоки в кінці', () {
    final files = CatalogPhotoCache.untar(tar({'a-0.webp': List.filled(700, 7), 'a-1.webp': [1, 2, 3]}));
    expect(files.keys, ['a-0.webp', 'a-1.webp']);
    expect(files['a-0.webp']!.length, 700);
    expect(files['a-1.webp'], [1, 2, 3]);
    expect(CatalogPhotoCache.untar(Uint8List(10)), isEmpty);
  });

  test('Архів фото: відхиляє некоректні імена й розміри записів', () {
    expect(CatalogPhotoCache.untar(tar({'notes.txt': [1]})), isEmpty);
    expect(CatalogPhotoCache.untar(tar({'folder/a-0.webp': [1]})), isEmpty);
    final malformed = tar({'a-0.webp': [1]});
    malformed.setRange(124, 136, '-0000000001\x00'.codeUnits);
    expect(CatalogPhotoCache.untar(malformed), isEmpty);
    expect(CatalogPhotoCache.untar(tar({'a-0.webp': [1]}).sublist(0, 513)), isEmpty);
    expect(CatalogPhotoCache.untar(tar({'a-0.webp': Uint8List(16 * 1024 * 1024)})), isEmpty);
  });

  test('Кеш фото: недопустимі імена не читають файли й не запускають завантаження', () async {
    final root = await Directory.systemTemp.createTemp('catalog_name');
    addTearDown(() => root.delete(recursive: true));
    final dir = await Directory('${root.path}/cache').create();
    await File('${root.path}/sample.webp').writeAsBytes([1]);
    CatalogPhotoCache.clear();
    CatalogPhotoCache.directory = () async => dir;
    var calls = 0;
    CatalogPhotoCache.fetcher = (_) async {
      calls++;
      return tar({'a-0.webp': [1]});
    };
    expect(await CatalogPhotoCache.get('../sample.webp'), isNull);
    expect(await CatalogPhotoCache.downloadBundle('invalid.txt'), isFalse);
    expect(calls, 0);
  });

  test('Один архів на вид: завантажується раз, фото зберігаються на телефоні', () async {
    final dir = await Directory.systemTemp.createTemp('catalog_photos');
    addTearDown(() => dir.delete(recursive: true));
    final urls = <String>[];
    CatalogPhotoCache.clear();
    CatalogPhotoCache.directory = () async => dir;
    CatalogPhotoCache.fetcher = (url) async {
      urls.add(url);
      return tar({'x-0.webp': [10], 'x-1.webp': [11]});
    };
    final r = await Future.wait([CatalogPhotoCache.get('x-0.webp'), CatalogPhotoCache.get('x-1.webp')]);
    expect(r, [
      [10],
      [11]
    ]);
    expect(urls, hasLength(1));
    expect(urls.single, endsWith('/catalog-photos/x.tar'));
    expect(File('${dir.path}/x-1.webp').readAsBytesSync(), [11]);
    // нове відкриття застосунку — з телефону, без мережі
    CatalogPhotoCache.clear();
    CatalogPhotoCache.fetcher = (_) async => fail('мережа не потрібна');
    expect(await CatalogPhotoCache.get('x-0.webp'), [10]);
  });

  test('Без мережі — null і повторна спроба наступного разу', () async {
    CatalogPhotoCache.clear();
    CatalogPhotoCache.directory = () async => null;
    var calls = 0;
    CatalogPhotoCache.fetcher = (_) async {
      calls++;
      return null;
    };
    expect(await CatalogPhotoCache.get('y-0.webp'), isNull);
    expect(await CatalogPhotoCache.get('y-0.webp'), isNull);
    expect(calls, 2);
  });

  testWidgets('Фото проявляється плавно лише першого разу; далі — одразу, без заглушки', (tester) async {
    CatalogPhotoCache.clear();
    CatalogPhotoCache.directory = () async => null;
    CatalogPhotoCache.fetcher = (_) async => tar({'z-0-c.webp': _png});
    Widget card() => const MaterialApp(home: SizedBox(width: 100, height: 100, child: CatalogPhoto(name: 'z-0-c.webp', speciesId: 'z')));
    await tester.pumpWidget(card());
    expect(find.byKey(const ValueKey('photo-placeholder')), findsOneWidget);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    final fade = tester.widget<FadeTransition>(find.byKey(const ValueKey('photo-image')));
    expect(fade.opacity.value, lessThan(1)); // починає проявлятися
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('photo-placeholder')), findsNothing);
    // Картка пішла з екрана й повернулась — фото одразу, без анімації й заглушки.
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pumpWidget(card());
    expect(find.byKey(const ValueKey('photo-placeholder')), findsNothing);
    expect(tester.widget<FadeTransition>(find.byKey(const ValueKey('photo-image'))).opacity.value, 1);
  });
  test('PERF-001: фото каталогу розкодовується під місце на екрані, не в повному розмірі', () {
    final b = Uint8List.fromList(_png);
    // мініатюра в квадратику 48 dp (список у статті, безпека) — не 480 px
    final small = catalogPhotoDecoded(b, BoxConstraints.tight(const Size(48, 48)), 3, BoxFit.cover) as ResizeImage;
    expect(small.width, coverDecodeWidth(const Size(48, 48), 3));
    expect(small.width, lessThan(480));
    // ціле фото в галереї — по ширині рамки
    final whole = catalogPhotoDecoded(b, BoxConstraints.tight(const Size(390, 600)), 2.75, BoxFit.contain) as ResizeImage;
    expect(whole.width, (390 * 2.75).ceil());
    // без меж — як є
    expect(catalogPhotoDecoded(b, const BoxConstraints(), 3, BoxFit.cover), isA<MemoryImage>());
  });

  testWidgets('Мініатюра в маленькій рамці показується вже зменшеною', (tester) async {
    CatalogPhotoCache.clear();
    CatalogPhotoCache.directory = () async => null;
    CatalogPhotoCache.fetcher = (_) async => tar({'s-0-t.webp': _png});
    await tester.pumpWidget(const MaterialApp(home: Center(child: SizedBox(width: 72, height: 72, child: CatalogPhoto(name: 's-0-t.webp', speciesId: 's')))));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    final img = tester.widget<Image>(find.descendant(of: find.byKey(const ValueKey('photo-image')), matching: find.byType(Image)));
    final dpr = tester.view.devicePixelRatio;
    expect((img.image as ResizeImage).width, coverDecodeWidth(const Size(72, 72), dpr));
  });
}

/// Найменший PNG 1×1.
final _png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==');
