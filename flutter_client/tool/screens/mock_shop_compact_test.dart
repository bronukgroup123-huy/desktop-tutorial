// Макет компактного магазину для PO (не підключений до застосунку): ідеї 1+2+3 від 2026-12-11.
//   1 — одна полиця на групу, гортається вбік; товари в соснових рамках (значки — без рамки);
//   2 — живий елемент поруч із назвою групи, а не над нею;
//   3 — гаманець — дерев'яна табличка в заголовку.
//   FLUTTER_ROOT=… flutter test tool/screens/mock_shop_compact_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_client/core/app_theme.dart';
import 'package:flutter_client/data/models/shop.dart';
import 'package:flutter_client/features/picks/mushroom_marker.dart';
import 'package:flutter_client/features/profile/trophy_cabinet.dart';
import 'package:flutter_client/features/shop/share_card_frame.dart';
import 'package:flutter_client/features/shop/shop_wall.dart';
import 'package:flutter_client/features/shop/shop_widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../test/shop_test.dart' show item, shopJson;

const _weights = ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold', 'Black'];

Future<void> _fonts() async {
  for (final family in ['Inter', 'Merriweather']) {
    final l = FontLoader(family);
    for (final w in _weights) {
      final f = File('assets/fonts/$family-$w.ttf');
      if (f.existsSync()) l.addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
    }
    await l.load();
  }
  final icons = File('${Platform.environment['FLUTTER_ROOT'] ?? ''}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())))).load();
}

const _ink = Color(0xFF3E2410);
const _halo = [Shadow(color: Color(0xCCFFF3DC), blurRadius: 6)];

ShopOverview _shop() => ShopOverview.fromJson(shopJson(balance: 140, groups: [
      {
        'kind': 'profile_bg',
        'title': 'Фон профілю',
        'hint': '',
        'items': [
          item('bg_birch_grove', 'Березовий гай', 60, owned: true, equipped: true, available: false, status: 'Вибрано'),
          item('bg_pine_forest', 'Сосновий бір', 60),
          item('bg_misty_morning', 'Туманний ранок', 90),
          item('bg_mushroom_meadow', 'Грибна галявина', 120),
          item('bg_fireflies', 'Нічні світлячки', 150),
          item('bg_winter', 'Зимовий ліс', 100),
          item('bg_autumn', 'Золота осінь', 100),
          item('bg_spring', 'Весняні зморшки', 100),
        ],
      },
      {
        'kind': 'trophy_shelf',
        'title': 'Поличка трофеїв',
        'hint': '',
        'items': [item('shelf_oak', 'Темний дуб', 60), item('shelf_pine', 'Соснова', 60), item('shelf_stone', "Кам'яна", 60)],
      },
      {
        'kind': 'pick_marker',
        'title': 'Значок моїх точок',
        'hint': '',
        'items': [
          item('marker_porcini', 'Білий гриб', 50, owned: true, equipped: true, available: false, status: 'Вибрано'),
          item('marker_red', 'Червоний', 30),
          item('marker_blue', 'Синій', 30),
          item('marker_chanterelle', 'Лисичка', 50),
          item('marker_gold', 'Золотий', 80),
        ],
      },
      {
        'kind': 'share_card',
        'title': 'Листівки «Поділитися»',
        'hint': '',
        'items': [item('card_forest', 'Лісова', 40), item('card_autumn', 'Осіння', 40), item('card_winter', 'Зимова', 40)],
      },
    ]));

/// 3 — гаманець у заголовку: дерев'яна табличка з монеткою.
class _BalancePlaque extends StatelessWidget {
  const _BalancePlaque(this.balance);

  final int balance;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(right: 12),
        padding: const EdgeInsets.fromLTRB(8, 5, 10, 5),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          image: const DecorationImage(image: AssetImage(kShopWallAsset), fit: BoxFit.cover, alignment: Alignment(0.3, 0.1)),
          border: Border.all(color: const Color(0x998A5A2B)),
          boxShadow: const [BoxShadow(color: Color(0x403E2410), blurRadius: 4, offset: Offset(0, 2))],
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const SporeCoin(size: 20),
          const SizedBox(width: 6),
          Text('$balance',
              style: const TextStyle(fontFamily: AppTheme.serif, fontSize: 17, fontWeight: FontWeight.w900, color: _ink, shadows: _halo)),
          const SizedBox(width: 4),
          const Icon(Icons.add_circle_rounded, size: 18, color: AppTheme.darkGreen),
        ]),
      );
}

/// 2 — живий елемент поруч із назвою.
Widget _live(ShopKind kind) => switch (kind) {
      ShopKind.profileBg => SizedBox(width: 168, child: ShopGarland(height: 92, items: kShopBundles.sublist(0, 4))),
      ShopKind.trophyShelf => const SizedBox(width: 90, child: ShopLantern(height: 100)),
      ShopKind.pickMarker => const SizedBox(width: 100, child: ShopCompass(height: 104)),
      ShopKind.shareCard =>
        const SizedBox(width: 150, child: ShopGarland(height: 92, items: kShopPostcards, style: kCardSwing, grip: 8, keyPrefix: 'pc')),
      _ => const SizedBox(),
    };

/// Мініатюрна соснова рамка з паспарту — як на стіні.
class _MiniFrame extends StatelessWidget {
  const _MiniFrame({required this.w, required this.h, required this.image});

  final double w, h;
  final String image;

  @override
  Widget build(BuildContext context) => Container(
        width: w,
        height: h,
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          image: const DecorationImage(image: AssetImage(kShopWallAsset), fit: BoxFit.cover, alignment: Alignment(0, 0.2)),
          border: Border.all(color: const Color(0x8C8A5A2B)),
          boxShadow: const [BoxShadow(color: Color(0x553E2410), blurRadius: 6, offset: Offset(0, 3))],
        ),
        child: Container(
          padding: const EdgeInsets.all(2.5),
          decoration: BoxDecoration(color: const Color(0xFFFBF6E8), borderRadius: BorderRadius.circular(5)),
          child: ClipRRect(borderRadius: BorderRadius.circular(3), child: Image.asset(image, fit: BoxFit.cover)),
        ),
      );
}

/// 1 — товар на полиці: рамка (значок — без рамки) стоїть на дошці, під дошкою — цінник і назва.
class _Tile extends StatelessWidget {
  const _Tile({required this.kind, required this.item});

  final ShopKind kind;
  final ShopItem item;

  static const goodsH = 92.0;

  @override
  Widget build(BuildContext context) {
    final Widget goods;
    double w;
    switch (kind) {
      case ShopKind.profileBg:
        w = 96;
        goods = _MiniFrame(w: w, h: 74, image: profileBgThumbAsset(item.id)!);
      case ShopKind.trophyShelf:
        w = 96;
        goods = _MiniFrame(w: w, h: 68, image: 'assets/shop/trophy_shelf/${item.id}_thumb.webp');
      case ShopKind.shareCard:
        w = 72;
        goods = _MiniFrame(w: w, h: goodsH, image: shareCardFrame(item.id)!.thumb);
      default:
        w = 70;
        goods = Image.asset(pickMarkerAsset(item.id)!.replaceFirst('.webp', '_thumb.webp'), width: 70, height: 70);
    }
    return SizedBox(
      width: w + 14,
      child: Column(children: [
        SizedBox(
          height: goodsH,
          child: Align(
            alignment: Alignment.bottomCenter,
            child: Stack(clipBehavior: Clip.none, children: [
              goods,
              if (item.equipped)
                const Positioned(
                  right: -5,
                  top: -5,
                  child: CircleAvatar(
                      radius: 10,
                      backgroundColor: AppTheme.darkGreen,
                      child: Icon(Icons.check_rounded, size: 14, color: Colors.white)),
                ),
            ]),
          ),
        ),
        const SizedBox(height: 26), // дошка полиці
        const SizedBox(height: 4),
        PriceTag(item: item),
        const SizedBox(height: 4),
        Text(item.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: _ink, shadows: _halo)),
      ]),
    );
  }
}

class _CompactPanel extends StatelessWidget {
  const _CompactPanel(this.shelf);

  final ShopShelf shelf;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: DecoratedBox(
          decoration: const BoxDecoration(boxShadow: [BoxShadow(color: Color(0x2E3E2410), blurRadius: 10, offset: Offset(0, 3))]),
          child: Stack(children: [
            const Positioned.fill(child: ShopWall()),
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              // назва і живий елемент — один рядок
              SizedBox(
                height: 104,
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const SizedBox(width: 30),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 40),
                      child: Align(alignment: Alignment.topLeft, child: BurnedTitle(shelf.title)),
                    ),
                  ),
                  _live(shelf.kind),
                  const SizedBox(width: 12),
                ]),
              ),
              // одна полиця, гортається вбік; дошка — на всю ширину панелі
              SizedBox(
                height: _Tile.goodsH + 26 + 4 + 26 + 4 + 18 + 6,
                child: Stack(children: [
                  const Positioned(left: 0, right: 0, top: _Tile.goodsH, child: PineWallShelf()),
                  ShaderMask(
                    shaderCallback: (r) => const LinearGradient(
                      colors: [Colors.white, Colors.white, Color(0x00FFFFFF)],
                      stops: [0, 0.88, 1],
                    ).createShader(r),
                    blendMode: BlendMode.dstIn,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      children: [for (final i in shelf.items) _Tile(kind: shelf.kind, item: i)],
                    ),
                  ),
                ]),
              ),
              const SizedBox(height: 14),
            ]),
          ]),
        ),
      );
}

class _MockShop extends StatelessWidget {
  const _MockShop();

  @override
  Widget build(BuildContext context) {
    final shop = _shop();
    return Scaffold(
      backgroundColor: AppTheme.backgroundColor,
      appBar: AppBar(
        backgroundColor: AppTheme.backgroundColor,
        title: Text('Магазин', style: AppTheme.appBarTitle),
        actions: [_BalancePlaque(shop.balance)],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 24),
        children: [
          for (final s in shop.shelves) ...[_CompactPanel(s), const SizedBox(height: 14)],
        ],
      ),
    );
  }
}

void main() {
  testWidgets('mock compact shop', (tester) async {
    await _fonts();
    const dpr = 1080 / 412;
    tester.view.physicalSize = const Size(1080, 2408 * 1.6);
    tester.view.devicePixelRatio = dpr;
    tester.platformDispatcher.accessibilityFeaturesTestValue = FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      home: const RepaintBoundary(child: _MockShop()),
    ));
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    final boundary = tester.renderObject<RenderRepaintBoundary>(find.byType(RepaintBoundary).first);
    await tester.runAsync(() async {
      final img = await boundary.toImage(pixelRatio: dpr);
      final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
      Directory('tool/screens/out/mock').createSync(recursive: true);
      File('tool/screens/out/mock/shop_compact.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    });
  });
}
