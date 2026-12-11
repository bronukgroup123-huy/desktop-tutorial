// ТИМЧАСОВИЙ макет картки товару (не для коміту): рендер пропозиції для PO.
//   MOCK_FONTS=assets/fonts flutter test --update-goldens tool/screens/mock_item_sheet_test.dart
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_client/core/app_theme.dart';
import 'package:flutter_client/data/models/shop.dart';
import 'package:flutter_client/features/shop/shop_wall.dart';
import 'package:flutter_client/features/shop/shop_widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const _weights = {400: 'Regular', 500: 'Medium', 600: 'SemiBold', 700: 'Bold', 800: 'ExtraBold', 900: 'Black'};

Future<void> _fonts() async {
  const dir = 'assets/fonts';
  for (final family in ['Inter', 'Merriweather']) {
    final l = FontLoader(family);
    for (final w in _weights.values) {
      final f = File('$dir/$family-$w.ttf');
      if (f.existsSync()) l.addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
    }
    await l.load();
  }
  final icons = File('${Platform.environment['FLUTTER_ROOT'] ?? ''}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())))).load();
}

const _ink = Color(0xFF3E2410);
const _wood = Color(0xFF8A5A2B);

ShopItem _item({required bool afford}) => ShopItem.fromJson({
      'id': 'bg_birch_grove',
      'title': 'Березовий гай',
      'price': 60,
      'price_label': '60 спор',
      'owned': false,
      'equipped': false,
      'available': true,
      'status_label': afford ? 'Можна купити' : 'Бракує 50 спор',
    });

/// Фото товару в дерев'яній рамці з паспарту — як картина на цвяху.
/// [t] — фаза 0..1 повільного циклу (6 с): рамка ледь гойдається на цвяху,
/// фото повільно «дихає» (наближення/зсув), по склу раз за цикл пробігає відблиск.
class _FramedPhoto extends StatelessWidget {
  const _FramedPhoto({this.t = 0});

  final double t;

  @override
  Widget build(BuildContext context) {
    final w = 2 * math.pi * t;
    final sway = -0.022 + 0.010 * math.sin(w);
    final zoom = 1.07 + 0.035 * math.sin(w);
    final pan = Offset(4 * math.cos(w), 2.5 * math.sin(w));
    // відблиск: проходить по склу за 30 % циклу, решту часу його немає
    final g = ((t - 0.15) / 0.30);
    return Transform.rotate(
      angle: sway,
      alignment: const Alignment(0, -1.15),
      child: Container(
        width: 196,
        height: 152,
        padding: const EdgeInsets.all(7),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          image: const DecorationImage(image: AssetImage(kShopWallAsset), fit: BoxFit.cover, alignment: Alignment(0, 0.2)),
          boxShadow: [
            BoxShadow(color: const Color(0x553E2410), blurRadius: 10, offset: Offset(-sway * 60, 5)),
          ],
          border: Border.all(color: _wood.withValues(alpha: 0.55)),
        ),
        child: Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: const Color(0xFFFBF6E8),
            borderRadius: BorderRadius.circular(7),
            boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 2, offset: Offset(0, 1))],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(5),
            child: Stack(fit: StackFit.expand, children: [
              Transform.translate(
                offset: pan,
                child: Transform.scale(
                  scale: zoom,
                  child: const Image(image: AssetImage('assets/shop/profile_bg/bg_birch_grove.webp'), fit: BoxFit.cover),
                ),
              ),
              if (g > 0 && g < 1)
                Opacity(
                  opacity: math.sin(math.pi * g) * 0.55,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment(-1.6 + 3.2 * g - 0.5, -1),
                        end: Alignment(-1.6 + 3.2 * g + 0.5, 1),
                        colors: const [Color(0x00FFFFFF), Color(0xAAFFFBEA), Color(0x00FFFFFF)],
                      ),
                    ),
                  ),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}

class _MockSheet extends StatelessWidget {
  const _MockSheet({required this.afford, this.t = 0});

  final bool afford;
  final double t;

  @override
  Widget build(BuildContext context) {
    final item = _item(afford: afford);
    final balance = afford ? 140 : 10;
    return Container(
      decoration: const BoxDecoration(
        color: AppTheme.backgroundColor,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        boxShadow: [BoxShadow(color: Color(0x33000000), blurRadius: 16, offset: Offset(0, -4))],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // смужка соснової дошки — картка продовжує стіну магазину
          Container(
            height: 26,
            decoration: const BoxDecoration(
              image: DecorationImage(image: AssetImage(kShopWallAsset), fit: BoxFit.cover, alignment: Alignment(0, -0.15)),
            ),
            alignment: Alignment.center,
            child: Container(
              width: 44,
              height: 5,
              decoration: BoxDecoration(color: const Color(0xCCFFF6E2), borderRadius: BorderRadius.circular(3)),
            ),
          ),
          Container(height: 2, color: _wood.withValues(alpha: 0.35)),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _FramedPhoto(t: t),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('ФОН ПРОФІЛЮ',
                              style: TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: 11.5,
                                  letterSpacing: 1.4,
                                  fontWeight: FontWeight.w700,
                                  color: AppTheme.darkGreen.withValues(alpha: 0.7))),
                          const SizedBox(height: 4),
                          const Text('Березовий гай',
                              style: TextStyle(
                                  fontFamily: 'Merriweather', fontSize: 20, height: 1.2, fontWeight: FontWeight.w800, color: AppTheme.darkGreen)),
                          const SizedBox(height: 12),
                          Transform.scale(scale: 1.35, alignment: Alignment.centerLeft, child: PriceTag(item: item)),
                          const SizedBox(height: 14),
                          Row(children: [
                            Icon(afford ? Icons.check_circle_rounded : Icons.hourglass_bottom_rounded,
                                size: 16, color: afford ? AppTheme.darkGreen : const Color(0xFFA0522D)),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(afford ? 'Можна купити' : 'Бракує 50 спор',
                                  style: TextStyle(
                                      fontFamily: 'Inter',
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w700,
                                      color: afford ? AppTheme.darkGreen : const Color(0xFFA0522D))),
                            ),
                          ]),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 22),
                // опис — як записка на крафт-папері з листочком
                Container(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFE6CC),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: _wood.withValues(alpha: 0.18)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 1),
                        child: Icon(Icons.eco_rounded, size: 20, color: AppTheme.darkGreen.withValues(alpha: 0.75)),
                      ),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'Світлий березовий гай у ранковому промінні — стане шапкою вашого профілю. '
                          'Рамка рівня лишається вашою: її дає рівень, а не покупка.',
                          style: TextStyle(fontFamily: 'Merriweather', fontSize: 13.5, height: 1.5, color: _ink),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                // гаманець і скільки до покупки
                Row(children: [
                  const SporeCoin(size: 18),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text.rich(TextSpan(children: [
                      const TextSpan(text: 'У гаманці '),
                      TextSpan(text: '$balance', style: const TextStyle(fontWeight: FontWeight.w800)),
                      TextSpan(text: afford ? ' спор — вистачає' : ' з 60 спор'),
                    ]), style: const TextStyle(fontFamily: 'Inter', fontSize: 13.5, color: _ink)),
                  ),
                ]),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: Stack(children: [
                    Container(height: 10, color: const Color(0x1F3E2410)),
                    FractionallySizedBox(
                      widthFactor: math.min(1, balance / 60),
                      child: Container(
                        height: 10,
                        decoration: const BoxDecoration(
                            gradient: LinearGradient(colors: [Color(0xFFE9B85C), Color(0xFFC98B2E)])),
                      ),
                    ),
                  ]),
                ),
                const SizedBox(height: 20),
                SizedBox(
                  height: 54,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppTheme.darkGreen,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                      textStyle: const TextStyle(fontFamily: 'Inter', fontSize: 16, fontWeight: FontWeight.w700),
                    ),
                    onPressed: () {},
                    icon: afford ? const SporeCoin(size: 20) : const Icon(Icons.forest_rounded),
                    label: Text(afford ? 'Купити за 60 спор' : 'Як заробити спори'),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  afford ? 'Куплене — назавжди. Вибрати можна будь-коли.' : 'Купити можна, коли назбираєте ще 50 спор.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontFamily: 'Inter', fontSize: 12.5, color: _ink.withValues(alpha: 0.65)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

void main() {
  for (final afford in [false, true]) {
    testWidgets('mock item sheet afford=$afford', (tester) async {
      await _fonts();
      tester.view.physicalSize = const Size(1080, 1400);
      tester.view.devicePixelRatio = 1080 / 412;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(fontFamily: 'Inter', colorSchemeSeed: AppTheme.darkGreen),
        home: Scaffold(
          backgroundColor: Colors.transparent,
          body: Align(alignment: Alignment.bottomCenter, child: RepaintBoundary(child: _MockSheet(afford: afford))),
        ),
      ));
      await tester.runAsync(() async {
        for (final a in [kShopWallAsset, 'assets/shop/profile_bg/bg_birch_grove.webp']) {
          await precacheImage(AssetImage(a), tester.element(find.byType(_MockSheet)));
        }
      });
      await tester.pump();
      final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.ancestor(of: find.byType(_MockSheet), matching: find.byType(RepaintBoundary)).first);
      await tester.runAsync(() async {
        final img = await boundary.toImage(pixelRatio: 1080 / 412);
        final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
        Directory('tool/screens/out/mock').createSync(recursive: true);
        File('tool/screens/out/mock/sheet_${afford ? 'buy' : 'short'}.png').writeAsBytesSync(bytes!.buffer.asUint8List());
      });
    });
  }

  testWidgets('mock item sheet animation frames', (tester) async {
    await _fonts();
    tester.view.physicalSize = const Size(1080, 1400);
    tester.view.devicePixelRatio = 1080 / 412;
    addTearDown(tester.view.reset);
    Widget app(double t) => MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(fontFamily: 'Inter', colorSchemeSeed: AppTheme.darkGreen),
          home: Scaffold(
            backgroundColor: Colors.transparent,
            body: Align(alignment: Alignment.bottomCenter, child: RepaintBoundary(child: _MockSheet(afford: false, t: t))),
          ),
        );
    await tester.pumpWidget(app(0));
    await tester.runAsync(() async {
      for (final a in [kShopWallAsset, 'assets/shop/profile_bg/bg_birch_grove.webp']) {
        await precacheImage(AssetImage(a), tester.element(find.byType(_MockSheet)));
      }
    });
    Directory('tool/screens/out/mock/anim').createSync(recursive: true);
    const n = 60; // 6 с × 10 кадрів
    for (var i = 0; i < n; i++) {
      await tester.pumpWidget(app(i / n));
      final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.ancestor(of: find.byType(_MockSheet), matching: find.byType(RepaintBoundary)).first);
      await tester.runAsync(() async {
        final img = await boundary.toImage(pixelRatio: 1080 / 412);
        final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
        File('tool/screens/out/mock/anim/f${i.toString().padLeft(2, '0')}.png').writeAsBytesSync(bytes!.buffer.asUint8List());
      });
    }
  });
}
