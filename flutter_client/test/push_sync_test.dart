// Тривоги Наглядача доходять, лише якщо сервер знає токен телефона: реєстрація під час запуску, після заміни
// токена, зняття — коли дозвіл забрали або вийшли з акаунта; з відкритим застосунком показуємо сповіщення самі.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_client/core/device_permissions.dart';
import 'package:flutter_client/core/push.dart';
import 'package:flutter_client/data/local/account_store.dart';
import 'package:flutter_client/data/models/me.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/data/repositories/auth_repository.dart';
import 'package:flutter_client/data/repositories/friends_repository.dart';
import 'package:flutter_client/features/navigation/push_sync.dart';
import 'package:flutter_client/features/profile/app_prefs.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'data/fake_adapter.dart';
import 'profile_test.dart' show FakeMe, registered;
import 'support/account.dart';
import 'support/memory_store.dart';

class _Phone extends DevicePermissions {
  Access push = Access.granted;
  String? token = 'tok-1';
  final tokens = StreamController<String>.broadcast();
  final notes = StreamController<PushNote>.broadcast();
  final shown = <PushNote>[];
  var deleted = 0;

  @override
  Future<void> pushReady() async {}
  @override
  Future<Access> pushAccess() async => push;
  @override
  Future<String?> pushToken() async => token;
  @override
  Future<void> deletePushToken() async => deleted++;
  @override
  Stream<String> pushTokenChanges() => tokens.stream;
  @override
  Stream<PushNote> foregroundPushes() => notes.stream;
  @override
  Future<void> showPush(PushNote note) async => shown.add(note);
  @override
  String get platform => 'android';
}

class _Auth implements AuthRepository {
  _Auth(this.log);
  final List<String> log;
  @override
  Future<void> signOut() async => log.add('signOut');
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  setUp(() => PushService.availableForTest = true);
  tearDown(() => PushService.availableForTest = false);

  late _Phone phone;
  late List<String> log;
  late MemoryStore store;
  late int status;

  Future<ProviderContainer> open(WidgetTester tester, {bool guest = false}) async {
    phone = _Phone();
    log = [];
    store = MemoryStore();
    status = 200;
    final (api, _) = makeClient((r) {
      log.add('${r.method} ${r.path} ${(r.data as Map)['token']}');
      return status == 200 ? const FakeResponse(200, {'data': {'ok': true}}) : FakeResponse(status, const {'error': 'x'});
    });
    late ProviderContainer container;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        devicePermissionsProvider.overrideWithValue(phone),
        localStoreProvider.overrideWithValue(store),
        accountOwnerProvider.overrideWith(TestOwner.new),
        authRepositoryProvider.overrideWithValue(_Auth(log)),
        friendsRepositoryProvider.overrideWithValue(FriendsRepository(api)),
        meProvider.overrideWith(() => FakeMe(Me.fromJson({...registered(), 'is_guest': guest}))),
      ],
      child: Consumer(builder: (context, ref, _) {
        container = ProviderScope.containerOf(context);
        ref.watch(pushSyncProvider);
        return const SizedBox();
      }),
    ));
    return container;
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  testWidgets('Запуск: токен на сервері без відкриття «Друзів»; новий токен — одразу; повтор того самого — ні', (tester) async {
    await open(tester);
    await settle(tester);
    expect(log, ['PUT /v1-friends/push tok-1']);

    phone.token = 'tok-2';
    phone.tokens.add('tok-2');
    await settle(tester);
    expect(log.last, 'PUT /v1-friends/push tok-2');

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settle(tester);
    expect(log.length, 2);
  });

  testWidgets('Дозвіл забрали в налаштуваннях телефону — пристрій знято, друг бачить, що тривога не дійде', (tester) async {
    await open(tester);
    await settle(tester);
    phone.push = Access.blocked;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settle(tester);
    expect(log.last, 'DELETE /v1-friends/push tok-1');
  });

  testWidgets('Сервер не прийняв токен — повтор за хвилину', (tester) async {
    await open(tester);
    status = 503;
    await settle(tester);
    final first = log.length;
    expect(first, greaterThan(0));
    status = 200;
    await tester.pump(pushSyncRetry);
    await settle(tester);
    expect(log.length, first + 1);
    await tester.pump(pushSyncRetry * 2);
    expect(log.length, first + 1);
  });

  testWidgets('Гість або сповіщення вимкнено в налаштуваннях — нічого не реєструємо', (tester) async {
    await open(tester, guest: true);
    await settle(tester);
    expect(log, isEmpty);

    await tester.pumpWidget(const SizedBox());
    final c = await open(tester);
    store.data[kPushOnKey] = false;
    await settle(tester);
    expect(log, isEmpty);
    expect(c.read(pushOnProvider), isNotNull);
  });

  testWidgets('«Сповіщення» вимкнули без зв\'язку — сервер дізнається, щойно він з\'явиться; чужий токен не чіпаємо', (tester) async {
    await open(tester);
    store.data[kPushOnKey] = false;
    store.data[kPushReleaseKey] = {'token': 'tok-old', 'owner': testOwner};
    status = 503;
    await settle(tester);
    expect(log.toSet(), {'DELETE /v1-friends/push tok-old'});
    log.clear();
    status = 200;
    await tester.pump(pushSyncRetry);
    await settle(tester);
    expect(log, ['DELETE /v1-friends/push tok-old']);
    expect(store.data.containsKey(kPushReleaseKey), isFalse);

    log.clear();
    store.data[kPushReleaseKey] = {'token': 'tok-old', 'owner': 'someone-else'};
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settle(tester);
    expect(log, isEmpty);
  });

  testWidgets('Застосунок відкритий: тривогу показуємо самі', (tester) async {
    await open(tester);
    await settle(tester);
    const alarm = (title: '🔴 SOS', body: '@Олена натиснула SOS', type: 'hike_sos', alarm: true);
    phone.notes.add(alarm);
    await settle(tester);
    expect(phone.shown, [alarm]);
  });

  testWidgets('Вихід: спершу знімаємо телефон зі сповіщень, потім сесію; без зв\'язку — стираємо токен', (tester) async {
    final c = await open(tester);
    await settle(tester);
    log.clear();
    unawaited(c.read(signOutProvider)());
    await settle(tester);
    expect(log, ['DELETE /v1-friends/push tok-1', 'signOut']);
    expect(phone.deleted, 0);

    log.clear();
    status = 503;
    unawaited(c.read(signOutProvider)());
    await settle(tester);
    expect(log.last, 'signOut');
    expect(phone.deleted, 1);
  });
}
