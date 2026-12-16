import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_client/data/local/local_store.dart';
import 'package:flutter_client/data/models/shop.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/data/repositories/me_repository.dart';
import 'package:flutter_client/features/rewards/reward_feed.dart';
import 'package:flutter_client/features/rewards/reward_fx.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'data/fake_adapter.dart';
import 'data/me_offline_test.dart' show FakeAuth;
import 'data/models_test.dart' show meJson;

/// Стрічка нарахувань (UI-032, PO 2026-12-16): нагороди з сервера → монетки в банку → позначка «показано».
void main() {
  RewardFeedItem item(int id, int amount, [String? label]) => RewardFeedItem(id: id, amount: amount, kind: 'x', label: label);

  group('rewardBursts', () {
    test('до трьох — кожне окремо, баланс наростає до підсумкового', () {
      final b = rewardBursts(RewardFeedPage(items: [item(1, 10, 'за першу покупку'), item(2, 20, 'за новий рівень')], balance: 100));
      expect(b.map((e) => e.amount), [10, 20]);
      expect(b.map((e) => e.balanceAfter), [80, 100]);
      expect(b.map((e) => e.label), ['за першу покупку', 'за новий рівень']);
      expect(b.every((e) => e.currency == RewardCurrency.spores), isTrue);
    });

    test('більше трьох — одна анімація з сумою «поки вас не було»', () {
      final b = rewardBursts(RewardFeedPage(items: [for (var i = 1; i <= 5; i++) item(i, 5)], balance: 60));
      expect(b, hasLength(1));
      expect(b.single.amount, 25);
      expect(b.single.balanceAfter, 60);
      expect(b.single.label, 'поки вас не було');
    });

    test('порожньо або нульові суми — нічого', () {
      expect(rewardBursts(const RewardFeedPage(items: [], balance: 5)), isEmpty);
      expect(rewardBursts(RewardFeedPage(items: [item(1, 0)], balance: 5)), isEmpty);
    });

    test('розбір відповіді сервера: биті рядки пропускає', () {
      final p = RewardFeedPage.fromJson({
        'items': [
          {'id': 3, 'amount': 15, 'kind': 'first_friend', 'label': 'за першого друга'},
          {'amount': 4},
          'зайве',
        ],
        'balance': 40,
      });
      expect(p.items.single.id, 3);
      expect(p.items.single.label, 'за першого друга');
      expect(p.balance, 40);
    });
  });

  group('RewardFeedNotifier', () {
    late Directory dir;
    late LocalStore store;
    late List<Map<String, dynamic>> pending;
    var guest = false;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('mr_feed_');
      store = LocalStore(dir);
      guest = false;
      pending = [
        {'id': 41, 'amount': 15, 'kind': 'first_friend', 'label': 'за першого друга'},
        {'id': 42, 'amount': 20, 'kind': 'level_up', 'label': 'за новий рівень'},
      ];
    });
    tearDown(() => dir.deleteSync(recursive: true));

    (ProviderContainer, FakeAdapter) container() {
      final (api, adapter) = makeClient((o) {
        if (o.queryParameters.containsKey('rewards')) return FakeResponse(200, {'data': {'items': pending, 'balance': 135}});
        if (o.path.endsWith('/rewards/seen')) {
          final upto = (o.data as Map)['upto'] as int;
          pending = [for (final p in pending) if ((p['id'] as int) > upto) p];
          return FakeResponse(200, {'data': {'seen': upto}});
        }
        if (o.method == 'POST') return const FakeResponse(200, {'data': {'ok': true}});
        return FakeResponse(200, {'data': {...meJson(), 'is_guest': guest}});
      });
      final c = ProviderContainer(overrides: [
        authRepositoryProvider.overrideWithValue(FakeAuth('u1')),
        localStoreProvider.overrideWithValue(store),
        apiClientProvider.overrideWithValue(api),
        meRepositoryProvider.overrideWithValue(MeRepository(api, store: store, userId: () => 'u1')),
      ]);
      addTearDown(c.dispose);
      return (c, adapter);
    }

    Iterable<RequestOptions> seen(FakeAdapter a) => a.requests.where((r) => r.path.endsWith('/rewards/seen'));

    test('є нараховане → анімації в черзі й позначка «показано» до найбільшого номера; удруге — нічого', () async {
      final (c, a) = container();
      await c.read(meProvider.future);
      await c.read(rewardFeedProvider.notifier).check(force: true);
      expect(c.read(rewardFxProvider).map((b) => b.amount), [15, 20]);
      expect(c.read(rewardFxProvider).last.balanceAfter, 135);
      expect(seen(a).single.data, {'upto': 42});
      await c.read(rewardFeedProvider.notifier).check(force: true);
      expect(c.read(rewardFxProvider), hasLength(2));
      expect(seen(a), hasLength(1));
    });

    test('без причини частіше ніж раз на хвилинку не питає', () async {
      final (c, a) = container();
      await c.read(meProvider.future);
      await c.read(rewardFeedProvider.notifier).check();
      await c.read(rewardFeedProvider.notifier).check();
      expect(a.requests.where((r) => r.queryParameters.containsKey('rewards')), hasLength(1));
    });

    test('гість — не питає взагалі', () async {
      guest = true;
      final (c, a) = container();
      await c.read(meProvider.future);
      await c.read(rewardFeedProvider.notifier).check(force: true);
      expect(a.requests.where((r) => r.queryParameters.containsKey('rewards')), isEmpty);
      expect(c.read(rewardFxProvider), isEmpty);
    });

    test('після дії (змінювальний запит) — перевіряє сам; після службових — ні', () async {
      final (c, a) = container();
      await c.read(meProvider.future);
      c.read(rewardFeedProvider);
      final api = c.read(apiClientProvider);
      await api.post('/v1-friends/push', body: const {});
      await Future<void>.delayed(RewardFeedNotifier.settle + const Duration(milliseconds: 200));
      expect(a.requests.where((r) => r.queryParameters.containsKey('rewards')), isEmpty);
      await api.post('/v1-shop/buy', body: const {'item': 'x'});
      await Future<void>.delayed(RewardFeedNotifier.settle + const Duration(milliseconds: 200));
      expect(a.requests.where((r) => r.queryParameters.containsKey('rewards')), hasLength(1));
      expect(c.read(rewardFxProvider), hasLength(2));
    });
  });
}

