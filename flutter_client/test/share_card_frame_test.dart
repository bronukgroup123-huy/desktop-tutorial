import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as image;

import 'package:flutter_client/data/models/analysis.dart';
import 'package:flutter_client/data/models/shop.dart';
import 'package:flutter_client/features/forecast/share_forecast.dart';
import 'package:flutter_client/features/shop/share_card_frame.dart';
import 'package:flutter_client/features/shop/shop_widgets.dart';

import 'data/analysis_test.dart' show resultJson;

void main() {
  test('рамки листівок — три товари з міграції, у ресурсах, вертикальні 1070×1470, з мініатюрою', () {
    expect(kShareCardFrames.keys, unorderedEquals(['card_forest', 'card_autumn', 'card_winter']));
    final migration = File('../supabase/migrations/20261211090000_share_cards_launch.sql').readAsStringSync();
    expect(File('pubspec.yaml').readAsStringSync(), contains('assets/shop/share_card/'));
    for (final f in kShareCardFrames.values) {
      expect(migration, contains("'${f.id}'"));
      final full = image.decodeWebP(File(f.asset).readAsBytesSync())!;
      expect((full.width, full.height), (1070, 1470), reason: f.id);
      final thumb = image.decodeWebP(File(f.thumb).readAsBytesSync())!;
      expect(thumb.width, lessThanOrEqualTo(300));
      expect(thumb.width / thumb.height, closeTo(ShareCardFrame.aspect, 0.01));
      // чисте поле — не менше половини листівки по кожній осі
      expect(1 - f.inset.left - f.inset.right, greaterThan(0.5));
      expect(1 - f.inset.top - f.inset.bottom, greaterThan(0.5));
    }
    expect(shareCardFrame(null), isNull);
    expect(shareCardFrame('card_unknown'), isNull);
  });

  group('листівка прогнозу', () {
    Future<void> pump(WidgetTester tester, String? frameId) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final res = resultJson();
      res['best_day'] = {'date': '2026-11-12', 'label': 'Найкращий день: завтра'};
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Center(
            child: ShareForecastCard(areaTitle: 'Ділянка 1', result: AnalysisResult.fromJson(res), frameId: frameId),
          ),
        ),
      ));
      await tester.pump();
    }

    testWidgets('вибрана рамка — вміст усередині рамки, без переповнення', (tester) async {
      await pump(tester, 'card_winter');
      expect(find.byKey(const ValueKey('share-frame-card_winter')), findsOneWidget);
      final card = find.byKey(const ValueKey('share-card'));
      expect(find.descendant(of: card, matching: find.text('Білий гриб')), findsOneWidget);
      expect(find.descendant(of: card, matching: find.text('Найкращий день: завтра')), findsOneWidget);
      final img = tester.widget<Image>(find.descendant(of: card, matching: find.byType(Image)).first);
      expect(((img.image as ResizeImage).imageProvider as AssetImage).assetName, 'assets/shop/share_card/card_winter.webp');
      expect(tester.getSize(card).width, 340);
      expect(tester.takeException(), isNull);
    });

    testWidgets('без рамки або невідома — біла картка, як раніше', (tester) async {
      await pump(tester, 'card_unknown');
      expect(find.byKey(const ValueKey('share-card')), findsOneWidget);
      expect(find.byType(FramedShareCard), findsNothing);
    });
  });

  testWidgets('у магазині листівка — вся рамка вертикально, а не іконка', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Center(child: ShopGoods(kind: ShopKind.shareCard, itemId: 'card_forest', size: 64))));
    expect(find.byIcon(Icons.style_rounded), findsNothing);
    final box = tester.getSize(find.byType(ShopGoods));
    expect(box.height, 64);
    expect(box.width, closeTo(64 * ShareCardFrame.aspect, 0.01));
    await tester.pumpWidget(const MaterialApp(home: Center(child: ShopGoods(kind: ShopKind.shareCard, itemId: 'card_new', size: 64))));
    expect(find.byIcon(Icons.style_rounded), findsOneWidget, reason: 'без картинки — іконка-«пакунок»');
  });
}
