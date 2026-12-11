import 'package:flutter/material.dart';
import 'package:flutter_client/data/models/shop.dart';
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

  testWidgets('товар без фото (значок, невідомий) — мініатюра на паспарту', (tester) async {
    await tester.pumpWidget(_host(ShopKind.pickMarker, 'marker_red', still: true));
    expect(find.byType(ShopGoods), findsOneWidget);
    await tester.pumpWidget(_host(ShopKind.unknown, 'from_future', still: true));
    expect(find.byType(ShopGoods), findsOneWidget);
  });

  testWidgets('анімація крутиться, поки картка відкрита; «зменшити анімацію» — нерухомо', (tester) async {
    await tester.pumpWidget(_host(ShopKind.profileBg, 'bg_birch_grove'));
    expect(tester.hasRunningAnimations, isTrue);
    Matrix4 frame() => tester.widget<Transform>(find.descendant(of: find.byType(ShopItemPhoto), matching: find.byType(Transform)).first).transform;
    final a = frame();
    await tester.pump(const Duration(seconds: 1));
    expect(frame(), isNot(equals(a)), reason: 'рамка ледь гойдається');

    await tester.pumpWidget(_host(ShopKind.profileBg, 'bg_birch_grove', still: true));
    await tester.pump();
    expect(tester.hasRunningAnimations, isFalse);
    final b = frame();
    await tester.pump(const Duration(seconds: 2));
    expect(frame(), equals(b));

    await tester.pumpWidget(const SizedBox());
    expect(tester.hasRunningAnimations, isFalse, reason: 'картку закрито — таймер зупинено');
  });
}
