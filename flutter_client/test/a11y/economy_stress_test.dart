// UI-001e: екрани, додані після UI-001d — «Магазин» (полиці з картинками товарів), «Спори», «Запрошення»,
// «Навчання», «Точки від друзів». Ті самі умови, що layout_stress_test.dart: малий екран, шрифт ×2,
// альбомна орієнтація. Падає на переповненні в коді lib/.
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_client/data/models/me.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/data/repositories/friends_repository.dart';
import 'package:flutter_client/data/repositories/picks_repository.dart';
import 'package:flutter_client/data/repositories/quiz_repository.dart';
import 'package:flutter_client/data/repositories/shop_repository.dart';
import 'package:flutter_client/features/friends/invite_screen.dart';
import 'package:flutter_client/features/learn/learn_screen.dart';
import 'package:flutter_client/features/picks/shared_picks_screen.dart';
import 'package:flutter_client/features/shop/shop_screen.dart';
import 'package:flutter_client/features/shop/spores_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import '../data/fake_adapter.dart';
import '../invite_test.dart' show inviteJson;
import '../learn_test.dart' show overview;
import '../profile_test.dart' show FakeMe, registered;
import '../shop_test.dart' show item, shopJson;
import 'layout_stress_test.dart' show stressCases;
import 'tabs_stress_test.dart' show pumpStress, scrollAll;

/// Усі три види товарів з картинками, найдовші назви й статуси.
Map<String, dynamic> fullShop() => shopJson(balance: 1240, groups: [
      {
        'kind': 'profile_bg',
        'title': 'Фон профілю',
        'hint': 'Шапка вашого профілю. Рамка рівня лишається за рівень',
        'equipped_id': 'bg_fireflies',
        'items': [
          item('bg_birch_grove', 'Березовий гай', 60, owned: true, available: false, status: 'Куплено'),
          item('bg_fireflies', 'Нічні світлячки', 150, owned: true, equipped: true, available: false, status: 'Вибрано'),
          item('bg_mushroom_meadow', 'Грибна галявина', 120),
          item('bg_winter', 'Зимовий ліс', 100, available: false, status: 'У продажу: грудень–лютий', season: 'грудень–лютий'),
          item('bg_spring', 'Весняні зморшки', 100, available: false, status: 'У продажу: березень–травень', season: 'березень–травень'),
        ],
      },
      {
        'kind': 'trophy_shelf',
        'title': 'Шафа трофеїв',
        'hint': 'Вітрина для медалей у профілі. Березова — у всіх безкоштовно',
        'equipped_id': null,
        'items': [
          item('shelf_pine', 'Соснова шафа', 40),
          item('shelf_oak', 'Темний дуб', 60, status: 'Бракує 20 спор'),
          item('shelf_stone', 'Кам\'яна шафа', 80),
        ],
      },
      {
        'kind': 'pick_marker',
        'title': 'Значок моїх точок',
        'hint': 'Бачите ви й друзі, з якими ви поділилися точкою. Публічні точки — стандартні',
        'equipped_id': null,
        'items': [item('marker_red', 'Червоний гриб', 30)],
      },
    ]);

Map<String, dynamic> sporesJson() => {
      'balance': 1240,
      'balance_label': '1240 спор',
      'history': [
        {'delta': 15, 'delta_label': '+15', 'label': 'Безпечний похід', 'date_label': '12 листопада'},
        {'delta': -150, 'delta_label': '−150', 'label': 'Покупка в магазині', 'date_label': '1 грудня'},
      ],
      'pending': [
        {'label': 'Друг за запрошенням', 'amount_label': '+50', 'status_label': 'Нарахується 5 грудня після 14:30'},
        {'label': 'Безпечний похід', 'amount_label': '+15', 'status_label': 'Перевіряється'},
      ],
      'rejected': [
        {
          'label': 'Безпечний похід',
          'reason_label': 'Похід завершено не кнопкою «Я вдома» або була тривога чи SOS',
          'date_label': '30 листопада'
        },
      ],
      'earn': [
        {
          'id': 'safe_hike',
          'label': 'Безпечний похід: «Я вдома» без тривоги, від 30 хв і від 1 км пішки',
          'amount_label': '+15',
          'limit_label': 'раз на добу · зараховується через 2 год'
        },
        {
          'id': 'referral',
          'label': 'Друг за запрошенням пройшов перший безпечний похід — обом',
          'amount_label': '+50',
          'limit_label': 'до 5 запрошень · зараховується через 3 доби'
        },
      ],
      'note': 'Спори — для прикрас і подарунків. Рівня не змінюють, не купуються й не передаються. '
          'Кожну подію сервер перевіряє, перш ніж нарахувати.',
    };

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  List<Override> shop() {
    final (api, _) = makeClient((r) {
      if (r.path.endsWith('/v1-shop')) return FakeResponse(200, {'data': fullShop()});
      if (r.path.endsWith('/v1-me') && r.queryParameters['spores'] == '1') return FakeResponse(200, {'data': sporesJson()});
      return const FakeResponse(404, {'error': 'not_found', 'message': 'ні'});
    });
    return [shopRepositoryProvider.overrideWithValue(ShopRepository(api))];
  }

  List<Override> invite() {
    final (api, _) = makeClient((r) => r.path.endsWith('/v1-friends/invite')
        ? FakeResponse(200, {'data': inviteJson(left: 3)})
        : const FakeResponse(404, {'error': 'not_found', 'message': 'ні'}));
    return [
      friendsRepositoryProvider.overrideWithValue(FriendsRepository(api)),
      meProvider.overrideWith(() => FakeMe(Me.fromJson(registered()))),
    ];
  }

  List<Override> learn() {
    final (api, _) = makeClient((r) => FakeResponse(200, {
          'data': overview(next: 'Наступна спроба на бали — завтра після 14:30', guest: null),
        }));
    return [quizRepositoryProvider.overrideWithValue(QuizRepository(api))];
  }

  List<Override> shared() {
    final (api, _) = makeClient((r) => const FakeResponse(200, {
          'data': {
            'picks': [
              {
                'id': '99999999-9999-4999-8999-999999999999',
                'lat': 50.45,
                'lng': 30.52,
                'is_exact': true,
                'species_id': 'boletus_edulis',
                'name_label': 'Білий гриб (боровик) — справжній',
                'shared_from_label': 'Від @Петро_Лісовий_Грибник',
                'date_label': '20 листопада 2026 р.',
              },
            ],
          },
        }));
    return [picksRepositoryProvider.overrideWithValue(PicksRepository(api, uploads: Dio()))];
  }

  final screens = <(String, Widget Function(), List<Override> Function())>[
    ('Магазин', () => const ShopScreen(), shop),
    ('Спори', () => const SporesScreen(), shop),
    ('Запрошення', () => const InviteScreen(), invite),
    ('Навчання', () => const LearnScreen(), learn),
    ('Точки від друзів', () => const SharedPicksScreen(), shared),
  ];

  for (final c in stressCases) {
    for (final (name, screen, overrides) in screens) {
      testWidgets('$name: ${c.name} — без переповнення', (tester) async {
        final overflows = <String>[];
        final original = FlutterError.onError;
        FlutterError.onError = (details) {
          final text = details.toString();
          if (!text.contains('overflowed')) return original?.call(details);
          final where = text.split('\n').firstWhere((l) => l.contains('/lib/'), orElse: () => '');
          overflows.add('${details.exceptionAsString().split('\n').first} ${where.trim()}');
        };
        addTearDown(() => FlutterError.onError = original);
        await pumpStress(tester, screen(), c, overrides: overrides());
        await scrollAll(tester);
        FlutterError.onError = original;
        expect(overflows, isEmpty);
      });
    }
  }

  testWidgets('Магазин: усі три полиці відмальовано (тест не проходить «порожнім»)', (tester) async {
    await pumpStress(tester, const ShopScreen(), stressCases[1], overrides: shop());
    expect(find.byKey(const ValueKey('shop-balance')), findsOneWidget);
    for (final kind in ['profile_bg', 'trophy_shelf', 'pick_marker']) {
      final shelf = find.byKey(ValueKey('shop-shelf-$kind'), skipOffstage: false);
      await tester.scrollUntilVisible(shelf, 300, scrollable: find.byType(Scrollable).first);
      expect(shelf, findsOneWidget, reason: kind);
    }
  });
}
