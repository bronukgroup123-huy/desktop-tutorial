// B9.6c: «Магазин» (товари на полицях, купити / вибрати / повернути стандартний) і «Спори».
// Усе — із сервера: ціни, статуси, підписи; покупка — POST v1-shop.
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_client/data/models/shop.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/data/repositories/shop_repository.dart';
import 'package:flutter_client/features/shop/shop_screen.dart';
import 'package:flutter_client/features/shop/spores_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'data/fake_adapter.dart';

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

  testWidgets('Полиці з товарами й цінниками; гаманець; сезонний — із замком', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpShop(tester);
    expect(find.text('40 спор'), findsOneWidget);
    expect(find.byKey(const ValueKey('shop-shelf-profile_bg')), findsOneWidget);
    expect(find.byKey(const ValueKey('shop-shelf-pick_marker')), findsOneWidget);
    expect(find.text('Фон профілю'), findsOneWidget);
    expect(find.text('Вибрано'), findsOneWidget, reason: 'цінник вибраного');
    expect(find.text('Ваше'), findsOneWidget, reason: 'цінник купленого');
    expect(find.text('150'), findsOneWidget);
    expect(find.byIcon(Icons.lock_clock_rounded), findsOneWidget, reason: 'не в сезон');
    expect(find.bySemanticsLabel(RegExp(r'^Червоний гриб\. Можна купити\. Ціна: 30 спор$')), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('Купити: картка → «Купити за 30 спор» → POST buy → підпис сервера, магазин оновлено', (tester) async {
    final (requests, posts) = await pumpShop(tester);
    await tester.tap(find.byKey(const ValueKey('shop-item-marker_red')));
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

  testWidgets('Не вистачає: кнопка недоступна з поясненням сервера і «Як заробити спори»', (tester) async {
    final (_, posts) = await pumpShop(tester);
    await tester.tap(find.byKey(const ValueKey('shop-item-bg_fireflies')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('shop-buy')), findsNothing);
    expect(tester.widget<FilledButton>(find.byKey(const ValueKey('shop-buy-disabled'))).onPressed, isNull);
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
    await tester.tap(find.byKey(const ValueKey('shop-item-bg_pine_forest')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('shop-equip')));
    await tester.pumpAndSettle();
    expect(find.text('Вибрано: Сосновий бір'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('shop-item-bg_birch_grove')));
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
    await tester.tap(find.byKey(const ValueKey('shop-item-marker_red')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('shop-buy')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('shop-item-error')), findsOneWidget);
    expect(find.textContaining('Бракує 20 спор'), findsOneWidget);
  });

  testWidgets('Гість: бачить полиці й підказку увійти, купити не може', (tester) async {
    final (_, posts) = await pumpShop(tester, shop: shopJson(guest: true));
    expect(find.byKey(const ValueKey('shop-guest')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('shop-item-marker_red')));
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
}
