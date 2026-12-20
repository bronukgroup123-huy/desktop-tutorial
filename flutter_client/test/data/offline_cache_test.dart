// PO 2026-12-20: «вкладки навчання, друзі, точки від друзів … не працюють без інтернету».
// Остання відповідь сервера — на телефоні; без зв'язку розділ відкривається з нею.
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_client/data/api/api_exception.dart';
import 'package:flutter_client/data/local/local_store.dart';
import 'package:flutter_client/data/local/offline_cache.dart';
import 'package:flutter_client/data/repositories/friends_repository.dart';
import 'package:flutter_client/data/repositories/picks_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_adapter.dart';

void main() {
  late Directory dir;
  late LocalStore store;
  late String uid;
  var mode = 'online';

  setUp(() {
    dir = Directory.systemTemp.createTempSync('mr_offline_');
    store = LocalStore(dir);
    uid = 'u1';
    mode = 'online';
  });
  tearDown(() => dir.deleteSync(recursive: true));

  FakeResponse server(RequestOptions o) => switch (mode) {
        'offline' => const FakeResponse.offline(),
        'error' => const FakeResponse(403, {'error': {'code': 'forbidden', 'message': 'ні'}}),
        _ => o.path.endsWith('/v1-picks/shared')
            ? const FakeResponse(200, {'data': {'picks': []}})
            : const FakeResponse(200, {
                'data': {
                  'friends': [],
                  'limits': {'label': 'Друзів: 3 з 50'},
                },
              }),
      };

  FriendsRepository friends() {
    final (api, _) = makeClient(server);
    return FriendsRepository(api, cache: OfflineCache(store, () => uid));
  }

  test('з мережею — свіже й збережене; без мережі — останнє збережене', () async {
    expect((await friends().overview()).limitLabel, 'Друзів: 3 з 50');
    mode = 'offline';
    expect((await friends().overview()).limitLabel, 'Друзів: 3 з 50');
  });

  test('без мережі й без збереженого — помилка мережі, як раніше', () async {
    mode = 'offline';
    expect(friends().overview(), throwsA(isA<ApiException>().having((e) => e.isNetworkError, 'network', isTrue)));
  });

  test('інший акаунт на тому ж телефоні чужого збереженого не бачить', () async {
    await friends().overview();
    uid = 'u2';
    mode = 'offline';
    expect(friends().overview(), throwsA(isA<ApiException>()));
  });

  test('відмова сервера не ховається за збереженим', () async {
    await friends().overview();
    mode = 'error';
    expect(friends().overview(), throwsA(isA<ApiException>().having((e) => e.isNetworkError, 'network', isFalse)));
  });

  test('точки від друзів — теж без мережі', () async {
    final (api, _) = makeClient(server);
    final picks = PicksRepository(api, uploads: Dio(), cache: OfflineCache(store, () => uid));
    expect(await picks.fetchShared(), isEmpty);
    mode = 'offline';
    expect(await picks.fetchShared(), isEmpty);
  });

  test('ключ файлу — лише безпечні символи', () {
    expect(OfflineCache.keyOf('friend_Oksana/../x'), 'offline_friend_oksana_.._x');
  });

  test('видалення акаунта стирає збережене', () async {
    await friends().overview();
    await OfflineCache(store, () => uid).clear();
    mode = 'offline';
    expect(friends().overview(), throwsA(isA<ApiException>()));
  });
}
