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
  tearDown(() => dir.deleteSync(recursive: true));

  (ProviderContainer, FakeAdapter) container(String? uid) {
    final (api, adapter) = makeClient((_) => online
        ? FakeResponse(200, {'data': {...meJson(), 'download_bonus': bonus}})
        : const FakeResponse.offline());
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

  test('завантажено → PATCH {downloaded}, монетки в банку (без тосту)', () async {
    final (c, a) = container('u1');
    await c.read(downloadBonusProvider.notifier).report(DownloadItem.basemap);
    expect(sent(a), ['basemap']);
    expect(c.read(downloadBonusProvider), isNull);
    final bursts = c.read(rewardFxProvider);
    expect(bursts, hasLength(1));
    expect(bursts.single.currency, RewardCurrency.spores);
    expect(bursts.single.amount, 10);
  });

  test('не нараховано, але є підпис (гість: «увійдіть…») — тост, без монеток', () async {
    bonus = {'awarded': false, 'amount': null, 'label': 'Увійдіть, щоб отримати спори'};
    final (c, _) = container('u1');
    await c.read(downloadBonusProvider.notifier).report(DownloadItem.basemap);
    expect(c.read(downloadBonusProvider), 'Увійдіть, щоб отримати спори');
    expect(c.read(rewardFxProvider), isEmpty);
    c.read(downloadBonusProvider.notifier).shown();
    expect(c.read(downloadBonusProvider), isNull);
  });

  test('той самий вид удруге — не повідомляється (і в наступному запуску)', () async {
    final (c, a) = container('u1');
    await c.read(downloadBonusProvider.notifier).report(DownloadItem.aiModel);
    await c.read(downloadBonusProvider.notifier).report(DownloadItem.aiModel);
    expect(sent(a), ['ai_model']);
    final (c2, a2) = container('u1');
    await c2.read(downloadBonusProvider.notifier).report(DownloadItem.aiModel);
    expect(sent(a2), isEmpty);
    // інший вид — так
    await c2.read(downloadBonusProvider.notifier).report(DownloadItem.catalogPhotos);
    expect(sent(a2), ['catalog_photos']);
  });

  test('без інтернету — мовчки, і наступного разу спробує ще', () async {
    online = false;
    final (c, a) = container('u1');
    await c.read(downloadBonusProvider.notifier).report(DownloadItem.basemap);
    expect(c.read(downloadBonusProvider), isNull);
    online = true;
    await c.read(downloadBonusProvider.notifier).report(DownloadItem.basemap);
    expect(sent(a).length, 2);
    expect(c.read(rewardFxProvider).single.amount, 10);
  });

  test('без бонусу (вже отримано) — без тосту; без входу — нічого не надсилає', () async {
    bonus = {'awarded': false, 'amount': null, 'label': null};
    final (c, _) = container('u1');
    await c.read(downloadBonusProvider.notifier).report(DownloadItem.basemap);
    expect(c.read(downloadBonusProvider), isNull);
    expect(c.read(rewardFxProvider), isEmpty);
    final (c2, a2) = container(null);
    await c2.read(downloadBonusProvider.notifier).report(DownloadItem.basemap);
    expect(a2.requests, isEmpty);
  });
}
