import 'dart:math' as math;
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_client/features/shop/shop_wall.dart';

Widget _host(Widget child, {bool still = false}) => MediaQuery(
      data: MediaQueryData(size: const Size(400, 800), disableAnimations: still),
      child: Directionality(textDirection: TextDirection.ltr, child: child),
    );

void main() {
  group('swingAngle', () {
    test('нуль до поштовху і в мить поштовху', () {
      expect(swingAngle(0.26, -0.1), 0);
      expect(swingAngle(0.26, 0), closeTo(0, 1e-9));
    });

    test('коливається і згасає', () {
      final first = swingAngle(0.26, 0.9 / 4).abs(); // перший максимум
      final later = swingAngle(0.26, 0.9 / 4 + 0.9).abs(); // через період
      expect(first, greaterThan(0.1));
      expect(later, lessThan(first * 0.25));
      expect(swingAngle(0.26, 3).abs(), lessThan(0.001));
      // знак змінюється — це розгойдування, а не відхилення в один бік
      expect(swingAngle(0.26, 0.9 / 4).sign, isNot(swingAngle(0.26, 0.9 * 3 / 4).sign));
    });
  });

  group('ShopGarland', () {
    testWidgets('дотик розгойдує пучок, сусіди — слабше, за 3 с усе стихає', (tester) async {
      final key = GlobalKey<ShopGarlandState>();
      await tester.pumpWidget(_host(ShopGarland(key: key)));
      final state = key.currentState!;
      final porcini = kShopBundles.indexWhere((b) => b.name == 'porcini');

      await tester.tap(find.byKey(const ValueKey('shop-bundle-porcini')));
      expect(state.isSwinging, isTrue);

      // пройти перший пік: шукаємо максимальні кути за першу секунду
      var main = 0.0, left = 0.0, right = 0.0, far = 0.0;
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        main = main > state.angleOf(porcini).abs() ? main : state.angleOf(porcini).abs();
        left = left > state.angleOf(porcini - 1).abs() ? left : state.angleOf(porcini - 1).abs();
        right = right > state.angleOf(porcini + 1).abs() ? right : state.angleOf(porcini + 1).abs();
        far = far > state.angleOf(porcini + 3).abs() ? far : state.angleOf(porcini + 3).abs();
      }
      expect(main, greaterThan(0.15));
      expect(left, inInclusiveRange(0.01, main * 0.4));
      expect(right, inInclusiveRange(0.01, main * 0.4));
      expect(far, 0);

      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(milliseconds: 16));
      expect(state.isSwinging, isFalse);
      expect(state.angleOf(porcini), 0);
    });

    testWidgets('другий дотик після затишшя знову розгойдує', (tester) async {
      final key = GlobalKey<ShopGarlandState>();
      await tester.pumpWidget(_host(ShopGarland(key: key)));
      await tester.tap(find.byKey(const ValueKey('shop-bundle-lavender')));
      await tester.pump(const Duration(milliseconds: 16)); // перший кадр тікера
      await tester.pump(const Duration(seconds: 4));
      await tester.pump(const Duration(milliseconds: 16));
      expect(key.currentState!.isSwinging, isFalse);

      await tester.tap(find.byKey(const ValueKey('shop-bundle-lavender')));
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 200));
      expect(key.currentState!.angleOf(0).abs(), greaterThan(0.1));
    });

    testWidgets('«зменшити анімацію» — пучки нерухомі', (tester) async {
      final key = GlobalKey<ShopGarlandState>();
      await tester.pumpWidget(_host(ShopGarland(key: key), still: true));
      await tester.tap(find.byKey(const ValueKey('shop-bundle-mint')));
      await tester.pump(const Duration(milliseconds: 200));
      expect(key.currentState!.isSwinging, isFalse);
      for (var i = 0; i < kShopBundles.length; i++) {
        expect(key.currentState!.angleOf(i), 0);
      }
    });

    testWidgets('усі пучки на мотузці, в межах ширини', (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_host(const ShopGarland()));
      for (final b in kShopBundles) {
        final rect = tester.getRect(find.byKey(ValueKey('shop-bundle-${b.name}')));
        expect(rect.left, greaterThanOrEqualTo(0), reason: b.name);
        expect(rect.right, lessThanOrEqualTo(400), reason: b.name);
        expect(rect.height, greaterThan(100), reason: b.name);
      }
    });
  });

  group('SunGlints', () {
    testWidgets('відблиски живуть, але оновлюються не частіше за kGlintFps', (tester) async {
      await tester.pumpWidget(_host(const SunGlints()));
      final painter = tester.widget<CustomPaint>(find.descendant(of: find.byType(SunGlints), matching: find.byType(CustomPaint))).painter! as GlintPainter;
      final changes = <double>[];
      painter.time.addListener(() => changes.add(painter.time.value));
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 1000 ~/ 60));
      }
      expect(changes.length, inInclusiveRange(10, kGlintFps + 1));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('«зменшити анімацію» — відблиски стоять', (tester) async {
      await tester.pumpWidget(_host(const SunGlints(), still: true));
      final painter = tester.widget<CustomPaint>(find.descendant(of: find.byType(SunGlints), matching: find.byType(CustomPaint))).painter! as GlintPainter;
      var changed = false;
      painter.time.addListener(() => changed = true);
      await tester.pump(const Duration(seconds: 1));
      expect(changed, isFalse);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    test('малює п\'ять відблисків', () {
      final recorder = ui.PictureRecorder();
      final canvas = _CountingCanvas(Canvas(recorder));
      GlintPainter(ValueNotifier(2.0)).paint(canvas, const Size(400, 800));
      expect(canvas.ovals, 5);
      recorder.endRecording();
    });
  });

  group('WallPainter — стіна під висоту панелі', () {
    double covered(List<(double, double, double, bool)> ps) => ps.fold(0.0, (a, p) => a + (p.$2 - p.$1));

    test('висока панель: листя вгорі, дошки повторюються (кожна друга віддзеркалена), мох унизу', () {
      final ps = WallPainter.pieces(2400);
      expect(ps.first, (0.0, kWallTopEnd * 1.0, 0.0, false));
      expect(ps.last, (kWallBottomStart * 1.0, kShopWallHeight * 1.0, 2400.0 - (kShopWallHeight - kWallBottomStart), false));
      final bands = ps.sublist(1, ps.length - 1);
      expect(bands.length, greaterThanOrEqualTo(2));
      expect(bands[0].$4, isFalse);
      expect(bands[1].$4, isTrue);
      // без щілин і накладань: кожна частина починається там, де скінчилась попередня
      var y = 0.0;
      for (final p in ps) {
        expect(p.$3, closeTo(y, 1e-9));
        y += p.$2 - p.$1;
      }
      expect(covered(ps), closeTo(2400, 1e-9));
    });

    test('панель рівно як малюнок — малюнок без змін', () {
      final ps = WallPainter.pieces(kShopWallHeight * 1.0);
      expect(covered(ps), closeTo(kShopWallHeight, 1e-9));
      expect(ps.where((p) => p.$4), isEmpty);
    });

    test('низька панель: середина коротша, мох однаково внизу', () {
      // нижча за верх і низ малюнка разом: середини немає, верх обрізається під низом
      const h = kWallTopEnd + (kShopWallHeight - kWallBottomStart) - 120.0;
      final ps = WallPainter.pieces(h);
      expect(ps.first.$2, h - (kShopWallHeight - kWallBottomStart));
      expect(ps.last.$3, h - (kShopWallHeight - kWallBottomStart));
      expect(covered(ps), closeTo(h, 1e-9));
    });

    testWidgets('панель групи: стіна на ширину панелі, живий елемент угорі, вміст під ним', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_host(const Align(
        alignment: Alignment.topCenter,
        child: ShopWallPanel(
          top: ShopGarland(height: 120),
          child: SizedBox(height: 300, child: Text('вміст')),
        ),
      )));
      await tester.pump(const Duration(milliseconds: 100));
      final panel = tester.getRect(find.byType(ShopWallPanel));
      expect(tester.getRect(find.byType(ShopWall)), panel);
      expect(tester.getTopLeft(find.text('вміст')).dy, greaterThanOrEqualTo(panel.top + 120));
      expect(find.byType(SunGlints), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('Листівки й ліхтар', () {
    testWidgets('листівки на прищіпках тріпочуть швидше за пучки, сусідні відгукуються', (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final key = GlobalKey<ShopGarlandState>();
      await tester.pumpWidget(_host(ShopGarland(
          key: key, height: 130, items: kShopPostcards, style: kCardSwing, grip: 8, keyPrefix: 'shop-postcard')));
      for (final c in kShopPostcards) {
        expect(find.byKey(ValueKey('shop-postcard-${c.name}')), findsOneWidget);
      }
      await tester.tap(find.byKey(const ValueKey('shop-postcard-forest')));
      var main = 0.0, side = 0.0;
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        main = math.max(main, key.currentState!.angleOf(1).abs());
        side = math.max(side, key.currentState!.angleOf(0).abs());
      }
      expect(main, greaterThan(0.12));
      expect(side, inInclusiveRange(0.03, main * 0.5));
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(milliseconds: 16));
      expect(key.currentState!.isSwinging, isFalse);
    });

    test('ліхтар гойдається повільніше й довше за пучок', () {
      expect(kLanternSwing.period, greaterThan(kBundleSwing.period));
      expect(kLanternSwing.decay, greaterThan(kBundleSwing.decay));
      expect(kCardSwing.period, lessThan(kBundleSwing.period));
    });

    testWidgets('ліхтар: дотик гойдає, полум\'я мерехтить, згасає за 5 с', (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final key = GlobalKey<ShopLanternState>();
      await tester.pumpWidget(_host(ShopLantern(key: key)));
      await tester.pump(const Duration(milliseconds: 100));
      final glow = tester.widget<CustomPaint>(find.byWidgetPredicate((w) => w is CustomPaint && w.painter is LanternGlowPainter));
      final flicker = (glow.painter! as LanternGlowPainter).flicker;
      final seen = <double>{};
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 67));
        seen.add(flicker.value);
      }
      expect(seen.length, greaterThan(5), reason: 'полум\'я живе');

      await tester.tap(find.byKey(const ValueKey('shop-lantern')));
      var maxAngle = 0.0;
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        maxAngle = math.max(maxAngle, key.currentState!.angle.abs());
      }
      expect(maxAngle, greaterThan(0.08));
      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(milliseconds: 16));
      expect(key.currentState!.isSwinging, isFalse);
      expect(key.currentState!.angle, 0);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('«зменшити анімацію» — ліхтар нерухомий, полум\'я рівне, кадрів не просить', (tester) async {
      final key = GlobalKey<ShopLanternState>();
      await tester.pumpWidget(_host(ShopLantern(key: key), still: true));
      await tester.tap(find.byKey(const ValueKey('shop-lantern')));
      await tester.pump(const Duration(milliseconds: 300));
      expect(key.currentState!.isSwinging, isFalse);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });
  });

  group('Компас', () {
    testWidgets('дотик: корпус гойдається, стрілка крутиться навколо півночі й заспокоюється', (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final key = GlobalKey<ShopCompassState>();
      await tester.pumpWidget(_host(ShopCompass(key: key)));
      expect(tester.binding.hasScheduledFrame, isFalse, reason: 'без дотику — нерухомий');
      await tester.tap(find.byKey(const ValueKey('shop-compass')));
      var body = 0.0, needle = 0.0;
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        body = math.max(body, key.currentState!.bodyAngle.abs());
        needle = math.max(needle, (key.currentState!.needleAngle + key.currentState!.bodyAngle).abs());
      }
      expect(body, inInclusiveRange(0.05, 0.2));
      expect(needle, greaterThan(0.6), reason: 'стрілка розгойдується значно ширше за корпус');
      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(milliseconds: 16));
      expect(key.currentState!.isSwinging, isFalse);
      expect(key.currentState!.needleAngle, 0, reason: 'стрілка знову на півночі');
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('«зменшити анімацію» — компас нерухомий', (tester) async {
      final key = GlobalKey<ShopCompassState>();
      await tester.pumpWidget(_host(ShopCompass(key: key), still: true));
      await tester.tap(find.byKey(const ValueKey('shop-compass')));
      await tester.pump(const Duration(milliseconds: 300));
      expect(key.currentState!.isSwinging, isFalse);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    test('корпус, стрілка й ковпачок є в assets, з прозорістю', () async {
      for (final path in [ShopCompass.bodyAsset, ShopCompass.needleAsset, ShopCompass.capAsset]) {
        final f = File(path);
        expect(f.existsSync(), isTrue, reason: path);
        final frame = await (await ui.instantiateImageCodec(f.readAsBytesSync())).getNextFrame();
        final px = await frame.image.toByteData();
        expect(px!.getUint8(3), 0, reason: '$path: кут прозорий');
      }
    });
  });

  group('малюнки стіни', () {
    test('стіна і всі пучки є в assets, пучки з прозорістю', () async {
      expect(File(kShopWallAsset).existsSync(), isTrue);
      for (final b in kShopBundles) {
        final f = File(b.asset);
        expect(f.existsSync(), isTrue, reason: b.asset);
        final codec = await ui.instantiateImageCodec(f.readAsBytesSync());
        final frame = await codec.getNextFrame();
        final img = frame.image;
        expect(img.height, 420, reason: b.asset);
        expect(img.width / img.height, closeTo(b.aspect, 0.01), reason: b.asset);
        // кут зверху ліворуч — прозорий (пучок вирізаний, без стіни)
        final px = await img.toByteData();
        expect(px!.getUint8(3), 0, reason: b.asset);
        expect(b.pivotX, inInclusiveRange(0.3, 0.7), reason: b.asset);
      }
    });

    test('ліхтар і листівки є в assets, з прозорістю', () async {
      for (final path in [ShopLantern.asset, for (final c in kShopPostcards) c.asset]) {
        final f = File(path);
        expect(f.existsSync(), isTrue, reason: path);
        final frame = await (await ui.instantiateImageCodec(f.readAsBytesSync())).getNextFrame();
        final px = await frame.image.toByteData();
        expect(px!.getUint8(3), 0, reason: '$path: кут прозорий');
      }
      for (final c in kShopPostcards) {
        expect(c.pivotX, inInclusiveRange(0.4, 0.6), reason: 'прищіпка посередині');
      }
    });

    test('assets/shop/wall/ підключено в pubspec', () {
      expect(File('pubspec.yaml').readAsStringSync(), contains('assets/shop/wall/'));
    });
  });
}

class _CountingCanvas implements Canvas {
  _CountingCanvas(this._inner);
  final Canvas _inner;
  int ovals = 0;

  @override
  void drawOval(Rect rect, Paint paint) {
    ovals++;
    _inner.drawOval(rect, paint);
  }

  @override
  void save() => _inner.save();
  @override
  void restore() => _inner.restore();
  @override
  void translate(double dx, double dy) => _inner.translate(dx, dy);
  @override
  void rotate(double radians) => _inner.rotate(radians);
  @override
  void scale(double sx, [double? sy]) => _inner.scale(sx, sy);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
