// B9.6 (PO 2026-12-06): 5 значків точок із крамниці. Сервер дає `marker_item` лише на приватній точці
// (своїй або поширеній мені); застосунок малює картинку значка з тим самим замком / подарунком,
// невідомий id — стандартний гриб. Публічні точки — стандартні.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_client/data/models/pick.dart';
import 'package:flutter_client/data/models/shop.dart';
import 'package:flutter_client/features/picks/mushroom_marker.dart';
import 'package:flutter_client/features/shop/shop_widgets.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> point({String? marker, String visibility = 'private'}) => {
      'id': '33333333-3333-4333-8333-333333333333',
      'lat': 50.45,
      'lng': 30.52,
      'is_exact': true,
      'is_mine': true,
      'visibility': visibility,
      'species_id': 'boletus_edulis',
      'name_label': 'Білий гриб',
      'status_label': 'Приватна точка',
      'marker_color': '#8e24aa',
      'shared_from_label': null,
      if (marker != null) 'marker_item': marker,
    };

void main() {
  test('Модель: значок автора з сервера; старий сервер без поля — стандартний', () {
    expect(MapPick.fromJson(point(marker: 'marker_gold')).markerItem, 'marker_gold');
    expect(MapPick.fromJson(point()).markerItem, isNull);
    expect(pickMarkerAsset('marker_gold'), 'assets/shop/pick_marker/marker_gold.webp');
    expect(pickMarkerAsset('marker_from_future'), isNull, reason: 'нова картинка — у новішій версії застосунку');
    expect(pickMarkerAsset(null), isNull);
  });

  test('Кожен значок є в застосунку: для карти й мініатюра крамниці, WebP', () {
    for (final id in kPickMarkerIds) {
      for (final f in ['$id.webp', '${id}_thumb.webp']) {
        final file = File('assets/shop/pick_marker/$f');
        expect(file.existsSync(), isTrue, reason: f);
        final b = file.readAsBytesSync();
        expect([String.fromCharCodes(b.sublist(0, 4)), String.fromCharCodes(b.sublist(8, 12))], ['RIFF', 'WEBP'], reason: f);
      }
    }
  });

  testWidgets('Значок для карти — PNG того ж розміру, що й гриб; прозоре тло', (tester) async {
    await tester.runAsync(() async {
      final bytes = File('assets/shop/pick_marker/marker_porcini.webp').readAsBytesSync();
      for (final (private, shared) in [(false, false), (true, false), (true, true)]) {
        final png = await shopMarkerPng(bytes: bytes, color: const Color(0xFF8E24AA), isPrivate: private, isShared: shared);
        final def = await mushroomMarkerPng(color: const Color(0xFF8E24AA), isPrivate: private, isShared: shared);
        expect(png.sublist(1, 4), 'PNG'.codeUnits);
        final a = (await (await ui.instantiateImageCodec(png)).getNextFrame()).image;
        final b = (await (await ui.instantiateImageCodec(def)).getNextFrame()).image;
        expect([a.width, a.height], [b.width, b.height], reason: 'вістря там само, де ніжка гриба');
        final px = (await a.toByteData(format: ui.ImageByteFormat.rawRgba))!;
        expect(px.getUint8(3), 0, reason: 'кут — прозорий, без білого квадрата');
      }
    });
  });

  testWidgets('Крамниця: значок точок — картинкою, без рамки', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Center(child: ShopGoods(kind: ShopKind.pickMarker, itemId: 'marker_red')),
    ));
    final img = tester.widget<Image>(find.byType(Image));
    expect(((img.image as ResizeImage).imageProvider as AssetImage).assetName, 'assets/shop/pick_marker/marker_red_thumb.webp');
    await tester.pumpWidget(const MaterialApp(
      home: Center(child: ShopGoods(kind: ShopKind.pickMarker, itemId: 'marker_from_future')),
    ));
    expect(find.byType(Image), findsNothing, reason: 'невідомий — іконка виду');
    expect(find.byIcon(Icons.location_on_rounded), findsOneWidget);
  });
}
