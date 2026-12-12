import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_client/data/models/shop.dart';
import 'package:flutter_client/features/profile/trophy_cabinet.dart';
import 'package:flutter_client/features/shop/shop_item_photo.dart';
import 'package:flutter_client/features/shop/shop_widgets.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(ShopKind kind, String id, {bool still = false}) => MediaQuery(
      data: MediaQueryData(disableAnimations: still, devicePixelRatio: 2.6),
      child: MaterialApp(home: Center(child: ShopItemPhoto(kind: kind, itemId: id, width: 196))),
    );

void main() {
  test('поза: легкий нахил, відблиск лише частину циклу, краї фото не визирають', () {
    var glints = 0;
    // найменша рамка (140 px) — паспарту всередині ≈ 118 × 87
    const innerW = 140 - 22.0, innerH = 140 / ShopItemPhoto.aspect - 22;
    for (var i = 0; i < 600; i++) {
      final p = itemPhotoPose(i / 600);
      expect(p.sway.abs(), lessThan(0.035), reason: 'рамка ледь гойдається, а не крутиться');
      expect(p.zoom, inInclusiveRange(1.0, 1.15));
      expect((p.zoom - 1) * innerW / 2, greaterThanOrEqualTo(p.pan.dx.abs()), reason: 'зсув у межах запасу наближення (x)');
      expect((p.zoom - 1) * innerH / 2, greaterThanOrEqualTo(p.pan.dy.abs()), reason: 'зсув у межах запасу наближення (y)');
      if (p.glint != null) {
        glints++;
        expect(p.glint, inExclusiveRange(0, 1));
      }
    }
    expect(glints / 600, closeTo(0.3, 0.01), reason: 'відблиск — раз за цикл, третину часу');
    expect(itemPhotoPose(0).glint, isNull);
  });

  testWidgets('фон профілю — повне фото в рамці, розкодоване під розмір рамки', (tester) async {
    await tester.pumpWidget(_host(ShopKind.profileBg, 'bg_birch_grove', still: true));
    final img = tester.widget<Image>(find.descendant(of: find.byType(ShopItemPhoto), matching: find.byType(Image)));
    final resized = img.image as ResizeImage;
    expect((resized.imageProvider as AssetImage).assetName, 'assets/shop/profile_bg/bg_birch_grove.webp');
    expect(resized.width, lessThanOrEqualTo(600), reason: 'не всі 1080 px');
    expect(tester.getSize(find.byType(ShopItemPhoto)), const Size(196, 152));
  });

  testWidgets('поличка трофеїв — уся шафа на всю рамку, як фон профілю', (tester) async {
    for (final id in CabinetStyle.shopIds) {
      await tester.pumpWidget(_host(ShopKind.trophyShelf, id, still: true));
      expect(find.byType(ShopGoods), findsNothing, reason: '$id: не маленька мініатюра на паспарту');
      final img = tester.widget<Image>(find.descendant(of: find.byType(ShopItemPhoto), matching: find.byType(Image)));
      final resized = img.image as ResizeImage;
      final asset = (resized.imageProvider as AssetImage).assetName;
      expect(asset, 'assets/shop/trophy_shelf/${id}_photo.webp');
      expect(File(asset).existsSync(), isTrue, reason: asset);
      expect(img.fit, BoxFit.cover, reason: 'заповнює рамку');
    }
    await tester.pumpWidget(_host(ShopKind.trophyShelf, 'shelf_from_future', still: true));
    expect(find.byType(ShopGoods), findsOneWidget, reason: 'картинки ще немає — запасна мініатюра');
  });

  testWidgets('значок і листівка — без рамки й більші; невідомий товар — мініатюра на паспарту', (tester) async {
    await tester.pumpWidget(_host(ShopKind.pickMarker, 'marker_red', still: true));
    expect(find.byKey(const ValueKey('shop-item-photo-marker')), findsOneWidget);
    expect(find.byType(ShopGoods), findsNothing, reason: 'без рамки й паспарту');
    expect(tester.getSize(find.byKey(const ValueKey('shop-item-photo-marker'))).height, greaterThan(150));

    await tester.pumpWidget(_host(ShopKind.shareCard, 'card_forest', still: true));
    final card = find.byKey(const ValueKey('shop-item-photo-card'));
    expect(card, findsOneWidget);
    expect(find.byType(ShopGoods), findsNothing);
    expect(tester.getSize(card).height, greaterThan(170), reason: 'більша за рамку з фото');

    await tester.pumpWidget(_host(ShopKind.pickMarker, 'marker_from_future', still: true));
    expect(find.byType(ShopGoods), findsOneWidget, reason: 'картинки ще немає в застосунку — запасна мініатюра');
    await tester.pumpWidget(_host(ShopKind.unknown, 'from_future', still: true));
    expect(find.byType(ShopGoods), findsOneWidget);
  });

  testWidgets('анімація — 30 кадрів/с без тікера, поки картка відкрита; «зменшити анімацію» — нерухомо', (tester) async {
    await tester.pumpWidget(_host(ShopKind.profileBg, 'bg_birch_grove'));
    expect(tester.binding.transientCallbackCount, 0, reason: 'не тікер: кадр — лише коли фаза змінилась');
    Matrix4 frame() => tester.widget<Transform>(find.descendant(of: find.byType(ShopItemPhoto), matching: find.byType(Transform)).first).transform;
    final a = frame();
    var frames = 0;
    void count(Duration _) => frames++;
    tester.binding.addPersistentFrameCallback(count);
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 1000 ~/ 60));
    }
    expect(frame(), isNot(equals(a)), reason: 'рамка ледь гойдається');

    await tester.pumpWidget(_host(ShopKind.profileBg, 'bg_birch_grove', still: true));
    await tester.pump();
    final b = frame();
    await tester.pump(const Duration(seconds: 2));
    expect(frame(), equals(b));
    expect(tester.binding.hasScheduledFrame, isFalse);

    await tester.pumpWidget(const SizedBox());
    expect(frames, greaterThan(0));
  });

  testWidgets('полиця: фон / шафа / листівка — у рамці; значок і невідомий товар — без', (tester) async {
    Future<bool> framed(ShopKind kind, String id) async {
      await tester.pumpWidget(MaterialApp(home: Center(child: ShelfGoods(kind: kind, itemId: id))));
      return find.byType(PineFrame).evaluate().isNotEmpty;
    }

    expect(await framed(ShopKind.profileBg, 'bg_birch_grove'), isTrue);
    expect(await framed(ShopKind.trophyShelf, 'shelf_oak'), isTrue);
    expect(await framed(ShopKind.shareCard, 'card_forest'), isTrue);
    expect(await framed(ShopKind.pickMarker, 'marker_red'), isFalse);
    expect(await framed(ShopKind.profileBg, 'bg_from_future'), isFalse, reason: 'картинки ще немає — запасна мініатюра');
    expect(find.byType(ShopGoods), findsOneWidget);
    expect(ShelfGoods.slotWidth(ShopKind.profileBg, 'bg_birch_grove'), greaterThan(ShelfGoods.slotWidth(ShopKind.pickMarker, 'marker_red')));
  });
}
