// B9.6 (PO 2026-12-03): березова шафа — стандартна для всіх; соснова, темний дуб, кам'яна й 8 фонів профілю — з магазину.
// Профіль бере фон і шафу з вибраного (`equipped` у v1-me), трофеї — на трьох полицях за темою.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'package:flutter_client/data/models/me.dart';
import 'package:flutter_client/data/models/trophies.dart';
import 'package:flutter_client/features/profile/trophy_cabinet.dart';
import 'package:flutter_test/flutter_test.dart';

import 'profile_test.dart' show registered;

void main() {
  test('Вибране з сервера: фон і шафа; невідомі застосунку — стандартні', () {
    final me = Me.fromJson({...registered(), 'equipped': {'profile_bg': 'bg_winter', 'trophy_shelf': 'shelf_oak', 'x': 5}});
    expect(me.equipped, {'profile_bg': 'bg_winter', 'trophy_shelf': 'shelf_oak'});
    expect(profileBgAsset(me.equipped['profile_bg']), 'assets/shop/profile_bg/bg_winter.webp');
    expect(profileBgAsset('bg_from_future'), isNull, reason: 'нова картинка — у новішій версії застосунку');
    expect(profileBgAsset(null), isNull);
    expect(cabinetFor('shelf_oak').bay, 'assets/shop/trophy_shelf/shelf_oak_bay.webp');
    expect(cabinetFor(null).bay, 'assets/shop/trophy_shelf/shelf_birch_bay.webp', reason: 'стандартна — береза');
    expect(cabinetFor('shelf_unknown').bay, 'assets/shop/trophy_shelf/shelf_birch_bay.webp');
    expect(Me.fromJson(registered()).equipped, isEmpty, reason: 'старий сервер без equipped');
  });

  test('Кожна картинка товару є в застосунку', () {
    for (final id in kProfileBgArt) {
      expect(File('assets/shop/profile_bg/$id.webp').existsSync(), isTrue, reason: id);
    }
    for (final id in CabinetStyle.shopIds) {
      for (final part in ['frame', 'bay', 'wall', 'thumb']) {
        expect(File('assets/shop/trophy_shelf/${id}_$part.webp').existsSync(), isTrue, reason: '${id}_$part');
      }
    }
  });

  Trophy t(String id, String group, {bool earned = false}) =>
      Trophy(id: id, title: id, tier: 'bronze', tierLabel: '', howLabel: '', earned: earned, group: group);

  test('Полиці за темою: знахідки й колекції, походи й друзі, знання й сезони; порожні — не показуємо', () {
    final shelves = shelvesFor([t('a', 'finds', earned: true), t('b', 'hikes'), t('c', 'species'), t('d', 'friends')], (_) {});
    expect([for (final s in shelves) s.label], ['ЗНАХІДКИ Й СЕЗОНИ', 'ПОХОДИ, ДРУЗІ Й ЗНАННЯ']);
    expect([for (final i in shelves.first.items) i.id], ['a', 'c']);
    // старий сервер без полиці — одна полиця
    final old = shelvesFor([t('a', ''), t('b', '')], (_) {});
    expect([old.length, old.first.items.length], [1, 2]);
    // невідома тема — на останню полицю
    final odd = shelvesFor([t('a', 'finds'), t('z', 'weird')], (_) {});
    expect(odd.last.items.map((i) => i.id), contains('z'));
  });

  // На телефоні (Impeller) рамка з'їжджала й не покривала шафу: centerSlice передавали в пікселях, а Flutter
  // чекає логічні одиниці (пікселі / scale) і сам множить на scale. Середина має лежати всередині картинки.
  testWidgets('Рамка шафи: середина в логічних одиницях і всередині картинки — для кожної шафи', (tester) async {
    for (final id in ['shelf_birch', ...CabinetStyle.shopIds]) {
      final style = cabinetFor(id);
      final size = await tester.runAsync(() async {
        final codec = await ui.instantiateImageCodec(File(style.frame).readAsBytesSync());
        final img = (await codec.getNextFrame()).image;
        return Size(img.width.toDouble(), img.height.toDouble());
      });
      final logical = Offset.zero & (size! / style.frameScale);
      final c = frameCenterSlice(style);
      expect(logical.contains(c.topLeft) && logical.contains(c.bottomRight - const Offset(1e-6, 1e-6)), isTrue,
          reason: '$id: $c поза ${logical.size}');
      await tester.pumpWidget(MaterialApp(
        home: SingleChildScrollView(child: TrophyCabinet(style: style, header: const Text('Трофеї'), shelves: const [])),
      ));
      final frame = tester
          .widgetList<DecoratedBox>(find.byType(DecoratedBox))
          .map((d) => d.decoration)
          .whereType<BoxDecoration>()
          .firstWhere((d) => d.image?.centerSlice != null);
      expect(frame.image!.centerSlice, c, reason: id);
    }
  });

  test('Медальйони вміщаються в полицю цілими: жоден видимий не обрізаний краєм', () {
    expect(((311 - 2 * kMedalPad + kMedalGap) / (cabinetMedalWidth(311) + kMedalGap)).round(), 4);
    expect(((361 - 2 * kMedalPad + kMedalGap) / (cabinetMedalWidth(361) + kMedalGap)).round(), 5);
    for (final shelf in [200.0, 278.0, 300.0, 340.0, 345.0, 360.0, 420.0, 600.0]) {
      final w = cabinetMedalWidth(shelf);
      final n = ((shelf - 2 * kMedalPad + kMedalGap) / (w + kMedalGap)).round();
      expect(w, greaterThanOrEqualTo(kMinMedal), reason: '$shelf');
      // скільки влазить по 60, але не більше п'яти: 360-dp телефон (полиця ~311) — чотири, 412 (~361) — пʼять
      expect(n, ((shelf - 2 * kMedalPad + kMedalGap) / (kMinMedal + kMedalGap)).floor().clamp(1, kShelfMedals), reason: '$shelf');
      expect(2 * kMedalPad + n * w + (n - 1) * kMedalGap, closeTo(shelf, 0.001), reason: '$shelf: $n по $w');
    }
  });

  test('Медальйон — якнайбільший, що влазить у місце по ширині й висоті (56…76)', () {
    // широке місце й багато висоти — упирається в стелю 76
    expect(cabinetBadgeSize(slotWidth: 120, shelfY: 200, textBottom: 50), kMaxBadge);
    // звичайний телефон: ширина місця 74 → 70, по висоті місця більше
    expect(cabinetBadgeSize(slotWidth: 74, shelfY: 130, textBottom: 51), 70);
    // великий шрифт з'їв висоту — менше, але не дрібніше за 56
    expect(cabinetBadgeSize(slotWidth: 74, shelfY: 120, textBottom: 60), 62);
    expect(cabinetBadgeSize(slotWidth: 74, shelfY: 90, textBottom: 60), kMinBadge);
    for (final shelf in [300.0, 345.0, 420.0]) {
      final w = cabinetMedalWidth(shelf);
      expect(cabinetBadgeSize(slotWidth: w, shelfY: 999, textBottom: 0), lessThanOrEqualTo(w), reason: 'не ширший за місце');
    }
  });

  group('Шафа в чужому профілі (PO 2026-12-06)', () {
    ({String id, String title, String group}) t(String id, String group) => (id: id, title: id, group: group);

    test('видно лише полиці, де є отриманий трофей; на них — лише отримані, без замків і прогресу', () {
      final shelves = publicShelvesFor([t('first_hike', 'hikes'), t('first_find', 'finds'), t('collection_5', 'species')]);
      expect(shelves.map((s) => s.label), ['ЗНАХІДКИ Й СЕЗОНИ', 'ПОХОДИ, ДРУЗІ Й ЗНАННЯ']);
      expect(shelves.first.items.map((i) => i.id), ['first_find', 'collection_5']);
      expect(shelves.expand((s) => s.items).every((i) => i.earned && i.progressLabel == null && i.onTap == null), isTrue);
    });

    test('трофей лише з «Знань і сезонів» — одна ця полиця', () {
      expect(publicShelvesFor([t('mycologist', 'knowledge')]).map((s) => s.label), ['ПОХОДИ, ДРУЗІ Й ЗНАННЯ']);
      expect(publicShelvesFor([t('autumn', 'seasons')]).map((s) => s.label), ['ЗНАХІДКИ Й СЕЗОНИ']);
    });

    test('без трофеїв — без полиць; старий сервер без полиць — одна «ОТРИМАНІ»; невідома полиця — на останню', () {
      expect(publicShelvesFor(const []), isEmpty);
      expect(publicShelvesFor([t('first_find', '')]).single.label, 'ОТРИМАНІ');
      expect(publicShelvesFor([t('new_one', 'future')]).single.label, 'ПОХОДИ, ДРУЗІ Й ЗНАННЯ');
    });
  });
}
