// B9.6 (PO 2026-12-03): березова шафа — стандартна для всіх; соснова, темний дуб, кам'яна й 8 фонів профілю — з магазину.
// Профіль бере фон і шафу з вибраного (`equipped` у v1-me), трофеї — на трьох полицях за темою.
import 'dart:io';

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
    expect([for (final s in shelves) s.label], ['ЗНАХІДКИ Й КОЛЕКЦІЇ', 'ПОХОДИ Й ДРУЗІ']);
    expect([for (final i in shelves.first.items) i.id], ['a', 'c']);
    // старий сервер без полиці — одна полиця
    final old = shelvesFor([t('a', ''), t('b', '')], (_) {});
    expect([old.length, old.first.items.length], [1, 2]);
    // невідома тема — на останню полицю
    final odd = shelvesFor([t('a', 'finds'), t('z', 'weird')], (_) {});
    expect(odd.last.items.map((i) => i.id), contains('z'));
  });
}
