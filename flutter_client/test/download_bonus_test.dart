import 'dart:io';

import 'package:flutter_client/data/download_bonus.dart';
import 'package:flutter_client/data/local/local_store.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/data/repositories/me_repository.dart';
import 'package:flutter_client/features/rewards/reward_fx.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'data/fake_adapter.dart';
import 'data/me_offline_test.dart' show FakeAuth;
import 'data/models_test.dart' show meJson;

/// «Спори» за завантаження для офлайну (PO 2026-12-06): клієнт повідомляє раз, підпис — із сервера.
void main() {
  late Directory dir;
  late LocalStore store;
  var online = true;
  var bonus = <String, dynamic>{'awarded': true, 'amount': 10, 'label': '+10 спор за офлайн карту'};

  setUp(() {
    dir = Directory.systemTemp.createTempSync('mr_bonus_');
    store = LocalStore(dir);
    online = true;
    bonus = {'awarded': true, 'amount': 10, 'label': '+10 спор за офлайн карту'};
  });
  // LocalStore може ще дописувати файл після кінця тесту — тимчасову теку прибираємо без падіння тесту
  // (CI main 82d8c3a: «Directory not empty» під час видалення)
  tearDown(() {
    try {
      dir.deleteSync(recursive: true);
    } on FileSystemException {
      // залишок у тимчасовій теці системи — не помилка тесту
    }
  });

  late FakeAdapter adapter0;

  (ProviderContainer, FakeAdapter) container(String? uid) {
    final (api, adapter) = makeClient((o) {
      if (!online) return const FakeResponse.offline();
      // стрічка нарахувань: нараховане за завантаження, поки не позначено «показано»
      if (o.queryParameters.containsKey('rewards')) {
        final shown = adapter0.requests.any((r) => r.path.endsWith('/rewards/seen'));
        return FakeResponse(200, {
          'data': {
            'items': [
              if (bonus['awarded'] == true && !shown) {'id': 7, 'amount': 10, 'kind': 'download', 'label': 'за завантаження'},
            ],
            'balance': 30,
          }
        });
      }
      if (o.path.endsWith('/rewards/seen')) return const FakeResponse(200, {'data': {'seen': 7}});
      return FakeResponse(200, {'data': {...meJson(), 'is_guest': false, 'download_bonus': bonus}});
    });
    adapter0 = adapter;
    final c = ProviderContainer(overrides: [
      authRepositoryProvider.overrideWithValue(FakeAuth(uid)),
      localStoreProvider.overrideWithValue(store),
      meRepositoryProvider.overrideWithValue(MeRepository(api, store: store, userId: () => uid)),
    ]);
    addTearDown(c.dispose);
    return (c, adapter);
  }

  List<Object?> sent(FakeAdapter a) =>
      [for (final r in a.requests) if (r.method == 'PATCH') (r.data as Map)['downloaded']];

  Future<void> report(ProviderContainer c, DownloadItem item) async {
    await c.read(downloadBonusProvider.notifier).report(item);
    await pumpEventQueue();
  }

  test('завантажено → PATCH {downloaded}, монетки зі стрічки в банку (без тосту), позначка «показано»', () async {
    final (c, a) = container('u1');
    await report(c, DownloadItem.basemap);
    expect(sent(a), ['basemap']);
    expect(c.read(downloadBonusProvider), isNull);
    final bursts = c.read(rewardFxProvider);
    expect(bursts, hasLength(1));
    expect(bursts.single.currency, RewardCurrency.spores);
    expect(bursts.single.amount, 10);
    expect(bursts.single.balanceAfter, 30);
    expect(bursts.single.label, 'за завантаження');
    expect(a.requests.where((r) => r.path.endsWith('/rewards/seen')).single.data, {'upto': 7});
  });

  test('не нараховано, але є підпис (гість: «увійдіть…») — тост, без монеток', () async {
    bonus = {'awarded': false, 'amount': null, 'label': 'Увійдіть, щоб отримати спори'};
    final (c, _) = container('u1');
    await report(c, DownloadItem.basemap);
    expect(c.read(downloadBonusProvider), 'Увійдіть, щоб отримати спори');
    expect(c.read(rewardFxProvider), isEmpty);
    c.read(downloadBonusProvider.notifier).shown();
    expect(c.read(downloadBonusProvider), isNull);
  });

  test('той самий вид удруге — не повідомляється (і в наступному запуску)', () async {
    final (c, a) = container('u1');
    await report(c, DownloadItem.aiModel);
    await report(c, DownloadItem.aiModel);
    expect(sent(a), ['ai_model']);
    final (c2, a2) = container('u1');
    await report(c2, DownloadItem.aiModel);
    expect(sent(a2), isEmpty);
    // інший вид — так
    await report(c2, DownloadItem.catalogPhotos);
    expect(sent(a2), ['catalog_photos']);
  });

  test('без інтернету — мовчки, і наступного разу спробує ще', () async {
    online = false;
    final (c, a) = container('u1');
    await report(c, DownloadItem.basemap);
    expect(c.read(downloadBonusProvider), isNull);
    online = true;
    await report(c, DownloadItem.basemap);
    expect(sent(a).length, 2);
    expect(c.read(rewardFxProvider).single.amount, 10);
  });

  test('без бонусу (вже отримано) — без тосту; без входу — нічого не надсилає', () async {
    bonus = {'awarded': false, 'amount': null, 'label': null};
    final (c, _) = container('u1');
    await report(c, DownloadItem.basemap);
    expect(c.read(downloadBonusProvider), isNull);
    expect(c.read(rewardFxProvider), isEmpty);
    final (c2, a2) = container(null);
    await report(c2, DownloadItem.basemap);
    expect(a2.requests, isEmpty);
  });
}
