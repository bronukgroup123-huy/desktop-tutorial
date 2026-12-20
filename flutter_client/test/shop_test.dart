// B9.6c: «Магазин» (товари на полицях, купити / вибрати / повернути стандартний) і «Спори».
// Усе — із сервера: ціни, статуси, підписи; покупка — POST v1-shop.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_client/data/api/api_exception.dart';
import 'package:flutter_client/data/local/local_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_client/data/models/shop.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/data/repositories/shop_repository.dart';
import 'package:flutter_client/features/shop/shop_item_photo.dart';
import 'package:flutter_client/features/shop/shop_screen.dart';
import 'package:flutter_client/features/shop/shop_wall.dart';
import 'package:flutter_client/features/shop/shop_widgets.dart';
import 'package:flutter_client/features/shop/spores_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'data/fake_adapter.dart';

/// Сховище в пам'яті (без файлів): щоб у віджет-тестах не чекати диска.
class MemoryStore extends LocalStore {
  MemoryStore() : super(Directory.systemTemp);
  final Map<String, Object?> data = {};

  @override
  Future<StoredEntry?> read(String key) async =>
      data.containsKey(key) ? StoredEntry(data: data[key], savedAt: DateTime(2026, 12, 11)) : null;

  @override
  Future<void> write(String key, Object? value, {String? etag, DateTime? savedAt}) async => data[key] = jsonDecode(jsonEncode(value));

  @override
  Future<void> writeIf(String key, Object? value, {required bool Function() canCommit}) async {
    if (canCommit()) await write(key, value);
  }

  @override
  Future<void> deleteByPrefix(String prefix, {String? except, String? keepPrefix}) async =>
      data.removeWhere((k, _) => k.startsWith(prefix) && k != except);
}

class _PausedCacheCleanup extends MemoryStore {
  final entered = Completer<void>();
  final resume = Completer<void>();

  @override
  Future<void> deleteByPrefix(String prefix, {String? except, String? keepPrefix}) async {
    entered.complete();
    await resume.future;
    await super.deleteByPrefix(prefix, except: except, keepPrefix: keepPrefix);
  }
}

Map<String, dynamic> item(String id, String title, int price,
        {bool owned = false, bool equipped = false, bool available = true, String status = 'Можна купити', String? season}) =>
    {
      'id': id,
      'title': title,
      'price': price,
      'price_label': '$price спор',
      'owned': owned,
      'equipped': equipped,
      'available': available,
      'season_label': season,
      'status_label': status,
    };

Map<String, dynamic> shopJson({int balance = 40, bool guest = false, List<Map<String, dynamic>>? groups}) => {
      'balance': guest ? 0 : balance,
      'balance_label': '${guest ? 0 : balance} спор',
      'can_buy': !guest,
      'guest_label': guest ? 'Купувати й вибирати — після входу через Google або Apple. Спори заробляються в акаунті' : null,
      'note': 'Куплене — назавжди. Спори не купуються за гроші й не дають переваг — лише вигляд',
      'groups': groups ??
          [
            {
              'kind': 'profile_bg',
              'title': 'Фон профілю',
              'hint': 'Шапка вашого профілю. Рамка рівня лишається за рівень',
              'equipped_id': 'bg_birch_grove',
              'items': [
                item('bg_birch_grove', 'Березовий гай', 60, owned: true, equipped: true, available: false, status: 'Вибрано'),
                item('bg_pine_forest', 'Сосновий бір', 60, owned: true, available: false, status: 'Куплено'),
                item('bg_fireflies', 'Нічні світлячки', 150, status: 'Бракує 110 спор'),
                item('bg_winter', 'Зимовий ліс', 100, available: false, status: 'У продажу: грудень–лютий', season: 'грудень–лютий'),
              ],
            },
            {
              'kind': 'pick_marker',
              'title': 'Значок моїх точок',
              'hint': 'Бачите ви й друзі, з якими ви поділилися точкою. Публічні точки — стандартні',
              'equipped_id': null,
              'items': [item('marker_red', 'Червоний гриб', 30)],
            },
          ],
    };

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  test('Модель магазину: полиці, товари, вид (і невідомий вид — без падіння)', () {
    final s = ShopOverview.fromJson(shopJson());
    expect([s.balance, s.balanceLabel, s.canBuy, s.shelves.length], [40, '40 спор', true, 2]);
    expect(s.shelves.first.kind, ShopKind.profileBg);
    expect(s.shelves.first.items.first.equipped, isTrue);
    final weird = ShopShelf.fromJson({'kind': 'hat', 'title': 'Капелюхи', 'items': []});
    expect([weird.kind, weird.kindWire], [ShopKind.unknown, 'hat']);
  });

  Future<(List<RequestOptions>, List<Map<String, dynamic>>)> pumpShop(
    WidgetTester tester, {
    Map<String, dynamic>? shop,
    FakeResponse Function(Map<String, dynamic> body)? onPost,
  }) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);
    stillWall(tester);
    final posts = <Map<String, dynamic>>[];
    final (api, adapter) = makeClient((RequestOptions r) {
      if (r.method == 'GET' && r.path.endsWith('/v1-shop')) return FakeResponse(200, {'data': shop ?? shopJson()});
      if (r.method == 'POST' && r.path.endsWith('/v1-shop')) {
        final body = jsonDecode(jsonEncode(r.data)) as Map<String, dynamic>;
        posts.add(body);
        return onPost?.call(body) ??
            FakeResponse(200, {
              'data': {'ok': true, 'balance': 10, 'balance_label': '10 спор', 'label': 'Куплено за 30 спор і вибрано'}
            });
      }
      return const FakeResponse(404, {'error': 'not_found', 'message': 'ні'});
    });
    await tester.pumpWidget(ProviderScope(
      overrides: [shopRepositoryProvider.overrideWithValue(ShopRepository(api))],
      child: const MaterialApp(home: ShopScreen()),
    ));
    await tester.pumpAndSettle();
    return (adapter.requests, posts);
  }

  testWidgets('Вітрина: одна картина, речі-кнопки на своїх місцях; товари — у панелі на дощаній стіні', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);
    final semantics = tester.ensureSemantics();
    final (api, _) = makeClient((_) => FakeResponse(200, {'data': shopJson()}));
    await tester.pumpWidget(ProviderScope(
      overrides: [shopRepositoryProvider.overrideWithValue(ShopRepository(api))],
      child: const MaterialApp(home: ShopScreen()),
    ));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.byKey(const ValueKey('shop-vitrina')), findsOneWidget, reason: 'тло — вітрина');
    // PO 2026-12-18: товарів на стіні немає — лише речі; для кожної групи із сервера — своя
    expect(find.byKey(const ValueKey('shop-item-bg_birch_grove')), findsNothing);
    expect(find.byKey(const ValueKey('shop-scene-paintings')), findsOneWidget);
    expect(find.byKey(const ValueKey('shop-scene-pins')), findsOneWidget);
    expect(find.byKey(const ValueKey('shop-scene-spores')), findsOneWidget, reason: 'скринька зі спорами — завжди');
    expect(find.byKey(const ValueKey('shop-scene-shelf')), findsNothing, reason: 'шаф у продажу немає — і полички немає');
    expect(find.byKey(const ValueKey('shop-scene-postcards')), findsNothing);
    expect(find.bySemanticsLabel('Фон профілю: 4 товари'), findsOneWidget);
    expect(find.bySemanticsLabel('Спори: як заробити'), findsOneWidget);
    expect(tester.binding.transientCallbackCount, 0, reason: 'у спокої — жодного тікера (PERF)');
    // речі на прилавку стоять на одній лінії, і все — в межах екрана
    final w = tester.view.physicalSize.width / tester.view.devicePixelRatio;
    final spores = tester.getRect(find.byKey(const ValueKey('shop-scene-spores')));
    final pins = tester.getRect(find.byKey(const ValueKey('shop-scene-pins')));
    expect(spores.bottom, closeTo(pins.bottom, 1));
    for (final r in [spores, pins, tester.getRect(find.byKey(const ValueKey('shop-scene-paintings')))]) {
      expect(r.left, greaterThanOrEqualTo(0));
      expect(r.right, lessThanOrEqualTo(w));
    }
    expect(tester.getRect(find.byKey(const ValueKey('shop-scene-paintings'))).bottom, lessThan(pins.top), reason: 'картини — на стіні над прилавком');
    // дотик — річ оживає (тікер), панель відкривається трохи згодом
    await tester.tap(find.byKey(const ValueKey('shop-scene-paintings')));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.binding.transientCallbackCount, greaterThan(0));
    expect(find.byKey(const ValueKey('shop-shelf-sheet-profile_bg')), findsNothing);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('shop-shelf-sheet-profile_bg')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('shop-item-bg_birch_grove')), matching: find.byWidgetPredicate((x) => x is PineFrame && x.oak)),
        findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('shop-item-bg_birch_grove')), matching: find.byType(PriceTag)), findsOneWidget);
    semantics.dispose();
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Скринька — «Спори»; новий вид товарів без речі — бирка на стіні', (tester) async {
    await pumpShop(tester, shop: shopJson(groups: [
      ...shopJson()['groups'] as List<Map<String, dynamic>>,
      {'kind': 'hat', 'title': 'Капелюхи', 'items': [item('hat_straw', 'Солом\'яний', 20)]},
    ]));
    expect(find.byKey(const ValueKey('shop-scene-other-hat')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('shop-scene-other-hat')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('shop-item-hat_straw')), findsOneWidget);
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('shop-scene-spores')));
    await tester.pumpAndSettle();
    expect(find.byType(SporesScreen), findsOneWidget);
  });

  testWidgets('Торбинка «Мої покупки»: усе куплене з усіх груп, звідси й вибрати', (tester) async {
    final (_, posts) = await pumpShop(tester,
        onPost: (_) => const FakeResponse(200, {
              'data': {'ok': true}
            }));
    expect(find.byKey(const ValueKey('shop-scene-bag')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('shop-scene-bag')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('shop-purchases')), findsOneWidget);
    // куплене — так, некуплене — ні; група без покупок — без полиці
    expect(find.byKey(const ValueKey('shop-item-bg_birch_grove')), findsOneWidget);
    expect(find.byKey(const ValueKey('shop-item-bg_pine_forest')), findsOneWidget);
    expect(find.byKey(const ValueKey('shop-item-bg_fireflies')), findsNothing);
    expect(find.byKey(const ValueKey('shop-shelf-pick_marker')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('shop-item-bg_pine_forest')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('shop-equip')));
    await tester.pumpAndSettle();
    expect(posts, [
      {'action': 'equip', 'kind': 'profile_bg', 'item_id': 'bg_pine_forest'}
    ]);
    expect(find.byKey(const ValueKey('shop-purchases')), findsOneWidget, reason: 'торбинка лишається відкритою');
  });

  testWidgets('Торбинка порожня — записка; у гостя — як купувати', (tester) async {
    await pumpShop(tester, shop: shopJson(groups: [
      {'kind': 'pick_marker', 'title': 'Значок моїх точок', 'items': [item('marker_red', 'Червоний гриб', 30)]},
    ]));
    await tester.tap(find.byKey(const ValueKey('shop-scene-bag')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('shop-purchases-empty')), findsOneWidget);
    expect(find.textContaining('Тут лежатимуть ваші покупки'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await pumpShop(tester, shop: shopJson(guest: true, groups: [
      {'kind': 'pick_marker', 'title': 'Значок моїх точок', 'items': [item('marker_red', 'Червоний гриб', 30)]},
    ]));
    await tester.tap(find.byKey(const ValueKey('shop-scene-bag')));
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byKey(const ValueKey('shop-purchases-empty')), matching: find.textContaining('після входу')), findsOneWidget);
  });

  testWidgets('Ліхтар, компас і листівки поки зняті зі стіни — групи компактні (PO 2026-12-15)', (tester) async {
    await pumpShop(tester, shop: shopJson(groups: [
      {'kind': 'profile_bg', 'title': 'Фон профілю', 'items': [item('bg_fireflies', 'Нічні світлячки', 80)]},
      {'kind': 'trophy_shelf', 'title': 'Поличка трофеїв', 'items': [item('shelf_oak', 'Темний дуб', 60)]},
      {'kind': 'pick_marker', 'title': 'Значок моїх точок', 'items': [item('marker_red', 'Червоний гриб', 30)]},
      {'kind': 'share_card', 'title': 'Листівки', 'items': [item('card_forest', 'Лісова', 40)]},
    ]));
    for (final k in ['shop-lantern-scene', 'shop-compass-scene', 'shop-postcards']) {
      expect(find.byKey(ValueKey(k)), findsNothing, reason: k);
    }
    expect(find.byKey(const ValueKey('shop-garland')), findsNothing, reason: 'мотузку з пучками прибрано (PO 2026-12-17)');
    // віджети лишаються в коді — повісимо деінде
    expect(parkedShopDecor(ShopKind.trophyShelf), isNotNull);
    expect(parkedShopDecor(ShopKind.pickMarker), isNotNull);
    expect(parkedShopDecor(ShopKind.shareCard), isNotNull);
    await openShelf(tester, 'trophy_shelf');
    // назва одразу над полицею: від верху групи до першого товару — лише висота назви
    final group = tester.getTopLeft(find.byKey(const ValueKey('shop-shelf-trophy_shelf'))).dy;
    final row = tester.getTopLeft(find.byKey(const ValueKey('shop-row-trophy_shelf'))).dy;
    expect(row - group, lessThan(50));
  });

  testWidgets('Опис групи — не на стіні, а в картці товару; полиці — соснові в тон стіни', (tester) async {
    await pumpShop(tester);
    const hint = 'Шапка вашого профілю. Рамка рівня лишається за рівень';
    expect(find.text(hint), findsNothing);
    await openShelf(tester, 'profile_bg');
    expect(find.text(hint), findsNothing, reason: 'і в панелі групи — лише товари');
    expect(find.byType(PineWallShelf), findsWidgets);
    await tapItem(tester, 'bg_fireflies');
    await tester.pumpAndSettle();
    expect(find.text(hint), findsOneWidget);
  });

  testWidgets('Полиці з товарами й цінниками; гаманець; сезонний — із замком', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpShop(tester);
    expect(balanceShown(tester), '40');
    await openShelf(tester, 'profile_bg');
    expect(find.byKey(const ValueKey('shop-shelf-profile_bg')), findsOneWidget);
    expect(find.byWidgetPredicate((w) => w is BurnedTitle && w.text == 'Фон профілю'), findsOneWidget);
    expect(find.bySemanticsLabel('Фон профілю'), findsOneWidget, reason: 'назва читається один раз, хоч і намальована шарами');
    expect(find.text('Вибрано'), findsOneWidget, reason: 'цінник вибраного');
    expect(find.text('Ваше'), findsOneWidget, reason: 'цінник купленого');
    expect(find.text('150'), findsOneWidget);
    expect(find.byIcon(Icons.lock_clock_rounded), findsOneWidget, reason: 'не в сезон');
    await openShelf(tester, 'pick_marker');
    expect(find.byKey(const ValueKey('shop-shelf-pick_marker')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp(r'^Червоний гриб\. Можна купити\. Ціна: 30 спор$')), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('Купити: картка → «Купити за 30 спор» → POST buy → підпис сервера, магазин оновлено', (tester) async {
    final (requests, posts) = await pumpShop(tester);
    await tapItem(tester, 'marker_red');
    await tester.pumpAndSettle();
    expect(find.text('Купити за 30 спор'), findsOneWidget);
    final before = requests.where((r) => r.method == 'GET').length;
    await tester.tap(find.byKey(const ValueKey('shop-buy')));
    await tester.pumpAndSettle();
    expect(posts, [
      {'action': 'buy', 'item_id': 'marker_red'}
    ]);
    expect(find.text('Куплено за 30 спор і вибрано'), findsOneWidget);
    expect(find.byKey(const ValueKey('shop-buy')), findsNothing, reason: 'картка закрилась');
    expect(requests.where((r) => r.method == 'GET').length, greaterThan(before), reason: 'баланс і полиці — заново із сервера');
  });

  testWidgets('Не вистачає: пояснення сервера, гаманець і головна кнопка «Як заробити спори»', (tester) async {
    final (_, posts) = await pumpShop(tester);
    await tapItem(tester, 'bg_fireflies');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('shop-buy')), findsNothing);
    expect(find.byKey(const ValueKey('shop-buy-disabled')), findsNothing, reason: 'замість сірої кнопки — як заробити');
    expect(find.byKey(const ValueKey('shop-item-status')), findsOneWidget);
    expect(find.byKey(const ValueKey('shop-item-wallet')), findsOneWidget);
    expect(find.byKey(const ValueKey('shop-item-helper')), findsOneWidget);
    expect(find.byType(ShopItemPhoto), findsOneWidget);
    expect(find.text('Купити можна, коли назбираєте ще 110 спор.'), findsOneWidget);
    expect(find.textContaining('з 150 спор', findRichText: true), findsOneWidget);
    expect(find.byKey(const ValueKey('shop-earn')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('shop-earn')));
    await tester.pumpAndSettle();
    expect(find.byType(SporesScreen), findsOneWidget);
    expect(posts, isEmpty);
  });

  testWidgets('Куплене — «Вибрати»; вибране — «Повернути стандартний» (item_id: null)', (tester) async {
    final (_, posts) = await pumpShop(tester,
        onPost: (_) => const FakeResponse(200, {
              'data': {'ok': true}
            }));
    await tapItem(tester, 'bg_pine_forest');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('shop-equip')));
    await tester.pumpAndSettle();
    expect(find.text('Вибрано: Сосновий бір'), findsOneWidget);
    await tapItem(tester, 'bg_birch_grove');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('shop-unequip')));
    await tester.pumpAndSettle();
    expect(posts, [
      {'action': 'equip', 'kind': 'profile_bg', 'item_id': 'bg_pine_forest'},
      {'action': 'equip', 'kind': 'profile_bg', 'item_id': null},
    ]);
  });

  testWidgets('Сервер відмовив (402): картка лишається, видно пояснення сервера', (tester) async {
    await pumpShop(
      tester,
      onPost: (_) => const FakeResponse(402, {'error': 'not_enough_spores', 'message': 'Бракує 20 спор: є 10 спор, потрібно 30 спор'}),
    );
    await tapItem(tester, 'marker_red');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('shop-buy')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('shop-item-error')), findsOneWidget);
    expect(find.textContaining('Бракує 20 спор'), findsOneWidget);
  });

  testWidgets('Гаманець — табличка в заголовку; дотик — «Як заробити»', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpShop(tester);
    final plaque = find.byKey(const ValueKey('shop-balance'));
    expect(find.descendant(of: find.byType(AppBar), matching: plaque), findsOneWidget);
    expect(find.bySemanticsLabel('У гаманці 40 спор. Як заробити спори'), findsOneWidget);
    await tester.tap(plaque);
    await tester.pumpAndSettle();
    expect(find.byType(SporesScreen), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('По три в ряд: кожна трійка на своїй полиці, нічого не обрізано; рамки — крім значків', (tester) async {
    await pumpShop(tester, shop: shopJson(groups: [
      {
        'kind': 'profile_bg',
        'title': 'Фон профілю',
        'items': [
          for (final id in ['bg_birch_grove', 'bg_pine_forest', 'bg_misty_morning', 'bg_fireflies', 'bg_winter', 'bg_autumn'])
            item(id, id, 60),
        ],
      },
      {'kind': 'trophy_shelf', 'title': 'Поличка трофеїв', 'items': [item('shelf_oak', 'Темний дуб', 60)]},
      {'kind': 'pick_marker', 'title': 'Значок моїх точок', 'items': [item('marker_red', 'Червоний гриб', 30)]},
      {'kind': 'share_card', 'title': 'Листівки', 'items': [item('card_forest', 'Лісова', 40)]},
    ]));
    await openShelf(tester, 'profile_bg');
    // PO 2026-12-14: по три фони в ряд, кожна трійка на своїй полиці; усе видно, без гортання вбік
    expect(find.descendant(of: find.byKey(const ValueKey('shop-row-profile_bg')), matching: find.byType(SingleChildScrollView)), findsNothing);
    const ids = ['bg_birch_grove', 'bg_pine_forest', 'bg_misty_morning', 'bg_fireflies', 'bg_winter', 'bg_autumn'];
    double y(String id) => tester.getTopLeft(find.byKey(ValueKey('shop-item-$id'))).dy;
    expect({for (final id in ids.sublist(0, 3)) y(id)}, hasLength(1), reason: 'перші три — в одному ряду');
    expect(y(ids[3]), greaterThan(y(ids[0])), reason: 'четвертий — на наступній полиці');
    final screenW = tester.view.physicalSize.width / tester.view.devicePixelRatio;
    for (final id in ids) {
      final r = tester.getRect(find.byKey(ValueKey('shop-item-$id')));
      expect(r.left, greaterThanOrEqualTo(0), reason: id);
      expect(r.right, lessThanOrEqualTo(screenW), reason: '$id не обрізаний краєм екрана');
    }
    Finder frameOf(String id) => find.descendant(of: find.byKey(ValueKey('shop-item-$id')), matching: find.byType(PineFrame));
    expect(frameOf('bg_birch_grove'), findsOneWidget);
    // PO 2026-12-17: товар займає всю свою комірку (≈ 90 % третини ряду), а не сталі 96 px
    final cell = tester.getSize(find.byKey(const ValueKey('shop-item-bg_birch_grove'))).width;
    final frame = tester.getSize(frameOf('bg_birch_grove')).width;
    expect(frame, greaterThan(96), reason: 'більший за колишній розмір');
    expect(frame, closeTo(cell * 0.9, 2), reason: 'на всю комірку');
    await openShelf(tester, 'trophy_shelf');
    expect(frameOf('shelf_oak'), findsOneWidget);
    await openShelf(tester, 'share_card');
    expect(frameOf('card_forest'), findsOneWidget);
    await openShelf(tester, 'pick_marker');
    expect(frameOf('marker_red'), findsNothing, reason: 'значок — без рамки');
  });

  testWidgets('Гість: бачить полиці й підказку увійти, купити не може', (tester) async {
    final (_, posts) = await pumpShop(tester, shop: shopJson(guest: true));
    expect(find.byKey(const ValueKey('shop-guest')), findsOneWidget);
    expect(balanceShown(tester), '—', reason: 'у гостя гаманця немає');
    await tapItem(tester, 'marker_red');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('shop-buy')), findsNothing);
    expect(find.textContaining('після входу'), findsWidgets);
    expect(posts, isEmpty);
  });

  testWidgets('Нічого не продається — порожня шафа й «спори вже можна заробляти»', (tester) async {
    await pumpShop(tester, shop: shopJson(groups: const []));
    expect(find.byKey(const ValueKey('shop-empty')), findsOneWidget);
    expect(find.textContaining('Полиці поки порожні'), findsOneWidget);
  });

  testWidgets('«Спори»: гаманець, що нараховується, як заробити, історія, не зараховано з причиною', (tester) async {
    tester.view.physicalSize = const Size(1080, 3600);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);
    final (api, _) = makeClient((RequestOptions r) => r.path.endsWith('/v1-me') && r.queryParameters['spores'] == '1'
        ? FakeResponse(200, {
            'data': {
              'balance': 18,
              'balance_label': '18 спор',
              'history': [
                {'delta': 3, 'delta_label': '+3', 'label': 'Чек-лист перед походом', 'date_label': '1 груд.'},
                {'delta': -60, 'delta_label': '−60', 'label': 'Покупка в магазині', 'date_label': '1 груд.'},
              ],
              'pending': [
                {'label': 'Безпечний похід', 'amount_label': '+15', 'status_label': 'Нарахується після 14:30'},
              ],
              'rejected': [
                {'label': 'Безпечний похід', 'reason_label': 'Пройдено менше 1 км або замало точок GPS', 'date_label': '30 лист.'},
              ],
              'earn': [
                {
                  'id': 'safe_hike',
                  'label': 'Безпечний похід',
                  'amount_label': '+15',
                  'limit_label': 'раз на добу · зараховується через 2 год'
                },
                {'id': 'referral', 'label': 'Друг за запрошенням', 'amount_label': '+50', 'limit_label': 'до 5 запрошень'},
              ],
              'note': 'Спори — для прикрас і подарунків.',
            },
          })
        : const FakeResponse(404, {'error': 'not_found', 'message': 'ні'}));
    await tester.pumpWidget(ProviderScope(
      overrides: [shopRepositoryProvider.overrideWithValue(ShopRepository(api))],
      child: const MaterialApp(home: SporesScreen()),
    ));
    await tester.pumpAndSettle();
    expect(find.text('18 спор'), findsOneWidget);
    expect(find.text('Нарахується після 14:30'), findsOneWidget);
    expect(find.byKey(const ValueKey('spores-earn-safe_hike')), findsOneWidget);
    expect(find.text('−60'), findsOneWidget);
    expect(find.textContaining('Пройдено менше 1 км'), findsOneWidget);
  });

  testWidgets('«Спори» для гостя: пояснення сервера (403)', (tester) async {
    final (api, _) = makeClient(
        (_) => const FakeResponse(403, {'error': 'registration_required', 'message': 'Спори — після входу через Google або Apple'}));
    await tester.pumpWidget(ProviderScope(
      overrides: [shopRepositoryProvider.overrideWithValue(ShopRepository(api))],
      child: const MaterialApp(home: SporesScreen()),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('spores-error')), findsOneWidget);
  });

  group('швидкість: збережений магазин (PERF)', () {
    test('репозиторій: зберігає відповідь для акаунта, стирає після покупки й вибору; без акаунта — не зберігає', () async {
      final store = MemoryStore();
      var user = 'User-1';
      final (api, adapter) = makeClient((RequestOptions r) {
        if (r.method == 'GET') return FakeResponse(200, {'data': shopJson(balance: 70)});
        return const FakeResponse(200, {'data': {'ok': true, 'label': 'ok'}});
      });
      final repo = ShopRepository(api, store: store, userId: () => user);
      expect(await repo.cachedShop(), isNull);
      await repo.shop();
      expect(store.data.keys, ['shop_user-1']);
      expect((await repo.cachedShop())!.balance, 70);
      user = 'other';
      expect(await repo.cachedShop(), isNull, reason: 'інший акаунт не бачить чужого балансу');
      user = 'User-1';
      await repo.buy('marker_red');
      expect(await repo.cachedShop(), isNull, reason: 'після покупки — лише свіжий стан');
      await repo.shop();
      await repo.equip('pick_marker', null);
      expect(store.data, isEmpty);
      final noUser = ShopRepository(api, store: store, userId: () => null);
      await noUser.shop();
      expect(store.data, isEmpty);
      expect(adapter.requests.where((r) => r.method == 'GET').length, 3);
    });

    test('a previous session cannot update another balance cache', () async {
      final store = MemoryStore();
      var uid = 'test-a';
      final started = Completer<void>();
      final answer = Completer<FakeResponse>();
      final (api, _) = makeClient((_) {
        if (uid == 'test-a') {
          started.complete();
          return answer.future;
        }
        return FakeResponse(200, {'data': shopJson(balance: 90)});
      });
      final repo = ShopRepository(api, store: store, userId: () => uid);
      final pending = repo.shop();
      final assertion = expectLater(pending,
          throwsA(isA<ApiException>().having((e) => e.code, 'code', 'session_changed')));
      await started.future;
      uid = 'test-b';
      expect((await repo.shop()).balance, 90);
      answer.complete(FakeResponse(200, {'data': shopJson(balance: 40)}));
      await assertion;
      expect((await repo.cachedShop())?.balance, 90);
      expect(store.data.keys, ['shop_test-b']);
    });

    test('pending shop action is not sent after the session changes', () async {
      final store = _PausedCacheCleanup();
      var uid = 'test-a';
      final (api, adapter) = makeClient((_) => const FakeResponse(200, {'data': {'ok': true}}));
      final repo = ShopRepository(api, store: store, userId: () => uid);
      final pending = repo.buy('fixture-item');
      final outcome = expectLater(pending,
          throwsA(isA<ApiException>().having((e) => e.code, 'code', ApiException.sessionChanged)));
      await store.entered.future;
      uid = 'test-b';
      store.resume.complete();
      await outcome;
      expect(adapter.requests, isEmpty);
    });

    test('зіпсований запис — як немає', () async {
      final store = MemoryStore()..data['shop_u'] = 'not a map';
      final (api, _) = makeClient((_) => const FakeResponse(500, {}));
      expect(await ShopRepository(api, store: store, userId: () => 'u').cachedShop(), isNull);
    });

    testWidgets('магазин відкривається одразу зі збереженого, свіжий — підміняє його', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.6;
      addTearDown(tester.view.reset);
      stillWall(tester);
      final store = MemoryStore()..data['shop_u'] = shopJson(balance: 40);
      final reply = Completer<FakeResponse>();
      final (api, _) = makeClient((RequestOptions r) => FakeResponse(200, {'data': shopJson(balance: 95)}));
      final slow = SlowShopRepository(api, store, reply.future);
      await tester.pumpWidget(ProviderScope(
        overrides: [shopRepositoryProvider.overrideWithValue(slow)],
        child: const MaterialApp(home: ShopScreen()),
      ));
      await tester.pump();
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsNothing, reason: 'без очікування мережі');
      expect(balanceShown(tester), '40');
      reply.complete(FakeResponse(200, {'data': shopJson(balance: 95)}));
      await tester.pumpAndSettle();
      expect(balanceShown(tester), '95');
    });

    testWidgets('мережа впала, а збережений є — магазин лишається зі збереженим', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.6;
      addTearDown(tester.view.reset);
      stillWall(tester);
      final store = MemoryStore()..data['shop_u'] = shopJson(balance: 40);
      final (api, _) = makeClient((_) => const FakeResponse(500, {'error': {'code': 'internal', 'message': 'ні'}}));
      await tester.pumpWidget(ProviderScope(
        overrides: [shopRepositoryProvider.overrideWithValue(ShopRepository(api, store: store, userId: () => 'u'))],
        child: const MaterialApp(home: ShopScreen()),
      ));
      await tester.pumpAndSettle();
      expect(balanceShown(tester), '40');
      expect(find.byKey(const ValueKey('shop-error')), findsNothing);
    });

    testWidgets('на полиці — мініатюри фонів (≈ 30 КБ), а не повні 1080×720', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: Center(child: ShopGoods(kind: ShopKind.profileBg, itemId: 'bg_winter', size: 64))));
      final deco = tester.widget<Container>(find.byType(Container).first).decoration! as BoxDecoration;
      final provider = (deco.image!.image as ResizeImage).imageProvider as AssetImage;
      expect(provider.assetName, 'assets/shop/profile_bg/bg_winter_thumb.webp');
      for (final f in Directory('assets/shop/profile_bg').listSync().whereType<File>().where((f) => !f.path.endsWith('_thumb.webp'))) {
        final thumb = File(f.path.replaceFirst('.webp', '_thumb.webp'));
        expect(thumb.existsSync(), isTrue, reason: f.path);
        expect(thumb.lengthSync(), lessThan(60 * 1024));
      }
    });
  });
}

/// Репозиторій, у якого свіжий магазин приходить, коли тест скаже (кеш — одразу).
class SlowShopRepository extends ShopRepository {
  SlowShopRepository(super.api, MemoryStore store, this.reply) : super(store: store, userId: () => 'u');
  final Future<FakeResponse> reply;

  @override
  Future<ShopOverview> shop() async {
    final r = await reply;
    return ShopOverview.fromJson((r.body as Map<String, dynamic>)['data'] as Map<String, dynamic>);
  }
}

/// Логіка покупок тестується з «зменшити анімацію»: тоді жива стіна нерухома і `pumpAndSettle`
/// не чекає вічних відблисків. Саму анімацію перевіряє `shop_wall_test.dart`.
/// Магазин «як на телефоні» для тестів швидкодії: анімації ввімкнені (або [still]), дані — фейкові.
Future<void> pumpShopForPerf(WidgetTester tester, Map<String, dynamic> shop, {bool still = false}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.6;
  addTearDown(tester.view.reset);
  if (still) stillWall(tester);
  final (api, _) = makeClient((_) => FakeResponse(200, {'data': shop}));
  await tester.pumpWidget(ProviderScope(
    overrides: [shopRepositoryProvider.overrideWithValue(ShopRepository(api))],
    child: const MaterialApp(home: ShopScreen()),
  ));
  // дочекатися даних і картинок, не чекаючи «тиші» (відблиски живуть завжди)
  for (var i = 0; i < 10; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Баланс на табличці гаманця в заголовку магазину.
String? balanceShown(WidgetTester tester) => tester.widget<Text>(find.byKey(const ValueKey('shop-balance-value'))).data;

void stillWall(WidgetTester tester) {
  tester.platformDispatcher.accessibilityFeaturesTestValue = FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
}

/// Річ вітрини для групи товарів.
const _sceneOf = {'profile_bg': 'paintings', 'trophy_shelf': 'shelf', 'pick_marker': 'pins', 'share_card': 'postcards'};

/// Відкрити панель групи [kind] дотиком до її речі на вітрині (відкриту панель іншої групи — спершу закрити).
Future<void> openShelf(WidgetTester tester, String kind) async {
  if (find.byKey(ValueKey('shop-shelf-sheet-$kind')).evaluate().isNotEmpty) return;
  if (find.byType(ShopShelfPanel).evaluate().isNotEmpty) {
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
  }
  await tester.tap(find.byKey(ValueKey('shop-scene-${_sceneOf[kind]}')));
  await tester.pumpAndSettle();
  expect(find.byKey(ValueKey('shop-shelf-sheet-$kind')), findsOneWidget);
}

/// Товари — у панелях груп (PO 2026-12-18): відкрити панель, де є товар, прокрутити до нього, торкнутися.
Future<void> tapItem(WidgetTester tester, String id) async {
  final item = find.byKey(ValueKey('shop-item-$id'));
  if (item.evaluate().isEmpty) {
    for (final kind in _sceneOf.keys) {
      if (find.byKey(ValueKey('shop-scene-${_sceneOf[kind]}')).evaluate().isEmpty) continue;
      await openShelf(tester, kind);
      if (item.evaluate().isNotEmpty) break;
    }
  }
  await tester.ensureVisible(item);
  await tester.pumpAndSettle();
  await tester.tap(item);
}
