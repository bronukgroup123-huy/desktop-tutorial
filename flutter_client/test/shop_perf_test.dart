// Бюджет швидкості магазину (PERF, PO 2026-12-11: стабільні 30–40 кадрів/с на телефоні).
//
// Справжні кадри/с міряються лише на пристрої (BLK-010). Тут — те, що їх визначає і що легко
// зламати непомітно: у спокої магазин не тримає тікерів (тікер = кадр щовертикаль, а Impeller
// щокадру малює весь екран заново), живі елементи оновлюються не частіше за свій годинник, і в
// магазині немає дорогих щокадрових ефектів — розмиття, масок, складних режимів змішування.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_client/data/models/shop.dart';
import 'package:flutter_client/features/shop/shop_screen.dart';
import 'package:flutter_client/features/shop/shop_wall.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'shop_test.dart' show item, pumpShopForPerf, shopJson;

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  final groups = [
    {
      'kind': 'profile_bg',
      'title': 'Фон профілю',
      'items': [for (final id in ['bg_birch_grove', 'bg_pine_forest', 'bg_misty_morning', 'bg_fireflies', 'bg_winter']) item(id, id, 60)],
    },
    {'kind': 'trophy_shelf', 'title': 'Поличка трофеїв', 'items': [item('shelf_oak', 'Темний дуб', 60)]},
    {'kind': 'pick_marker', 'title': 'Значок моїх точок', 'items': [item('marker_red', 'Червоний гриб', 30)]},
    {'kind': 'share_card', 'title': 'Листівки', 'items': [item('card_forest', 'Лісова', 40)]},
  ];

  testWidgets('у спокої: жодного тікера і жодного годинника — живих елементів на стіні немає (PO 2026-12-15)', (tester) async {
    await pumpShopForPerf(tester, shopJson(groups: groups));
    expect(find.byType(ShopLantern), findsNothing);
    expect(find.byType(ShopCompass), findsNothing);
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 1000 ~/ 60));
      expect(tester.binding.transientCallbackCount, 0, reason: 'тікер просив би кадр щовертикаль (кадр $i)');
    }
    expect(shopGlintClock.isRunning, isFalse, reason: 'полум\'я ліхтаря не горить — годинник не потрібен');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('відкрита картка товару: магазин під нею стоїть, живе лише фото (30 кадрів/с)', (tester) async {
    await pumpShopForPerf(tester, shopJson(groups: groups));
    await tester.tap(find.byKey(const ValueKey('shop-scene-paintings')));
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.tap(find.byKey(const ValueKey('shop-item-bg_pine_forest')));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.byType(ShopItemSheet), findsOneWidget);
    expect(shopGlintClock.isRunning, isFalse);
    expect(tester.binding.transientCallbackCount, 0);
    Navigator.of(tester.element(find.byType(ShopItemSheet))).pop();
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('знятий ліхтар (parkedShopDecor): полум\'я на годиннику kGlintFps, тікер лише на час гойдання', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: parkedShopDecor(ShopKind.trophyShelf)))));
    expect(shopGlintClock.isRunning, isTrue);
    var ticks = 0;
    void onTick() => ticks++;
    shopGlintClock.addListener(onTick);
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 1000 ~/ 60));
      expect(tester.binding.transientCallbackCount, 0);
    }
    shopGlintClock.removeListener(onTick);
    expect(ticks, inInclusiveRange(kGlintFps - 1, kGlintFps + 1));
    await tester.tap(find.byKey(const ValueKey('shop-lantern')));
    await tester.pump(const Duration(milliseconds: 16));
    expect(tester.binding.transientCallbackCount, greaterThan(0));
    await tester.pump(const Duration(seconds: 6));
    await tester.pump(const Duration(milliseconds: 16));
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pumpWidget(const SizedBox());
    expect(shopGlintClock.isRunning, isFalse);
  });

  testWidgets('у магазині немає розмитих тіней, розмитого тексту й масок', (tester) async {
    await pumpShopForPerf(tester, shopJson(groups: groups), still: true);
    final list = find.byType(ShopScreen);
    final blurred = <String>[];
    for (final e in find.descendant(of: list, matching: find.byWidgetPredicate((_) => true)).evaluate()) {
      final w = e.widget;
      if (w is ShaderMask || w is BackdropFilter || w is ImageFiltered) blurred.add('${w.runtimeType}');
      final deco = switch (w) {
        DecoratedBox(:final decoration) => decoration,
        Container(:final decoration) => decoration,
        _ => null,
      };
      if (deco is BoxDecoration && (deco.boxShadow ?? const []).any((s) => s.blurRadius > 0)) blurred.add('BoxShadow у ${e.toStringShort()}');
      final style = switch (w) {
        Text(:final style) => style,
        RichText(:final text) => text.style,
        _ => null,
      };
      if ((style?.shadows ?? const []).any((s) => s.blurRadius > 0)) blurred.add('тінь тексту в ${e.toStringShort()}');
    }
    expect(blurred, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  test('у коді магазину немає щокадрово дорогих ефектів', () {
    final bad = RegExp(r'MaskFilter\.blur|BlendMode\.(screen|overlay|multiply|softLight|hardLight|colorDodge|colorBurn)|ShaderMask|BackdropFilter|ImageFilter\.blur|blurRadius:\s*[1-9]');
    final found = <String>[];
    for (final f in Directory('lib/features/shop').listSync().whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (!lines[i].trimLeft().startsWith('//') && bad.hasMatch(lines[i])) found.add('${f.path}:${i + 1}: ${lines[i].trim()}');
      }
    }
    expect(found, isEmpty);
  });
}
