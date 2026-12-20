// PROD-004 (PO 2026-12-20): «Кіт … має чітко раз в день давати спори».
// Розбудили кота → забрати сьогоднішній подарунок; повтор — підпис; немає зв'язку — не мовчить.
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_client/data/local/local_store.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/data/repositories/me_repository.dart';
import 'package:flutter_client/features/cat/cat_gift.dart';
import 'package:flutter_client/features/rewards/reward_fx.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'data/fake_adapter.dart';
import 'data/me_offline_test.dart' show FakeAuth;
import 'data/models_test.dart' show meJson;

void main() {
  late Directory dir;
  late LocalStore store;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('mr_cat_');
    store = LocalStore(dir);
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<(String?, FakeAdapter, WidgetRef)> wake(WidgetTester tester, FakeResponse Function(RequestOptions) gift,
      {bool guest = false}) async {
    var claimed = false;
    final (api, adapter) = makeClient((o) {
      if (o.path.endsWith('/cat-gift')) {
        final r = gift(o);
        claimed = r.status == 200 && (r.body as Map?)?['data']?['awarded'] == true;
        return r;
      }
      if (o.queryParameters.containsKey('rewards')) {
        return FakeResponse(200, {
          'data': {
            'items': [if (claimed) {'id': 7, 'amount': 4, 'kind': 'cat_gift', 'label': 'подарунок від кота'}],
            'balance': 44,
          },
        });
      }
      if (o.method == 'POST') return const FakeResponse(200, {'data': {'ok': true}});
      return FakeResponse(200, {'data': {...meJson(), 'is_guest': guest}});
    });
    late WidgetRef ref;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWithValue(FakeAuth('u1')),
        localStoreProvider.overrideWithValue(store),
        apiClientProvider.overrideWithValue(api),
        meRepositoryProvider.overrideWithValue(MeRepository(api, store: store, userId: () => 'u1')),
      ],
      child: Consumer(builder: (context, r, _) {
        ref = r;
        return const SizedBox();
      }),
    ));
    String? note;
    await tester.runAsync(() async {
      await ref.read(meProvider.future);
      note = await wakeCatGift(ref, const Offset(10, 10));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    return (note, adapter, ref);
  }

  testWidgets('перше пробудження за добу — спори летять від кота, без підпису', (tester) async {
    final (note, a, ref) = await wake(
        tester, (_) => const FakeResponse(200, {'data': {'awarded': true, 'amount': 4, 'balance': 44, 'label': '+4 спори'}}));
    expect(note, isNull);
    expect(a.requests.where((r) => r.path.endsWith('/cat-gift')), hasLength(1));
    expect(ref.read(rewardFxProvider).map((b) => b.amount), [4]);
  });

  testWidgets('удруге того ж дня — підпис «сьогодні вже приніс»', (tester) async {
    final (note, _, _) = await wake(tester,
        (_) => const FakeResponse(200, {'data': {'awarded': false, 'amount': 0, 'label': 'Сьогодні кіт уже приніс подарунок'}}));
    expect(note, 'Сьогодні кіт уже приніс подарунок');
  });

  testWidgets('немає зв\'язку — підпис, а не тиша (подарунок чекає)', (tester) async {
    final (note, _, _) = await wake(tester, (_) => const FakeResponse.offline());
    expect(note, kCatGiftLaterNote);
  });

  testWidgets('гість — у базу не йде, нічого', (tester) async {
    final (note, a, _) = await wake(tester, (_) => const FakeResponse(200, {'data': {}}), guest: true);
    expect(note, isNull);
    expect(a.requests.where((r) => r.path.endsWith('/cat-gift')), isEmpty);
  });
}
