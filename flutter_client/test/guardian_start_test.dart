// Старт походу з Наглядачем, коли відповідь сервера загубилась: похід на сервері не лишається без телефону
// (інакше Наглядач отримає хибну тривогу), а Наглядач — без походу.
import 'package:dio/dio.dart';
import 'package:flutter_client/data/api/api_exception.dart';
import 'package:flutter_client/data/local/account_store.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/data/repositories/guardian_repository.dart';
import 'package:flutter_client/features/safety/guardian/guardian_session.dart';
import 'package:flutter_client/features/safety/hike/hike_controller.dart';
import 'package:flutter_client/features/safety/hike/hike_device.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'data/fake_adapter.dart';
import 'guardian_test.dart' show hikeId, ownerHike, petro;
import 'safety_hike_test.dart' show FakeHikeDevice;
import 'support/account.dart';
import 'support/memory_store.dart';

/// Сервер із пам'яттю: один незакритий похід, старт за `client_id` — без дубля.
class _Server {
  String? open;
  var starts = 0;
  final actions = <String>[];
  final tracks = <Map<String, dynamic>>[];

  /// Запит виконано, а відповідь не дійшла.
  bool loseReply = false;
  bool offline = false;
  int? refuse;

  FakeResponse call(RequestOptions r) {
    if (offline) return const FakeResponse.offline();
    final reply = _do(r);
    return loseReply ? const FakeResponse.offline() : reply;
  }

  Map<String, dynamic> get _hike => {...ownerHike(), 'client_id': open};

  FakeResponse _do(RequestOptions r) {
    if (r.method == 'GET') {
      return FakeResponse(200, {
        'data': {'guardians': [], 'invites': [], 'watching': [], 'watched': [], 'hike': open == null ? null : _hike},
      });
    }
    final b = r.data as Map<String, dynamic>;
    actions.add(b['action'] as String);
    switch (b['action']) {
      case 'start':
        if (refuse != null) return FakeResponse(refuse!, const {'error': 'guardian_not_accepted', 'message': 'Наглядач не погодився'});
        if (open != null && open != b['client_id']) return const FakeResponse(409, {'error': 'hike_already_active'});
        if (open == null) starts++;
        open = b['client_id'] as String;
        return FakeResponse(200, {'data': {'hike': _hike}});
      case 'finish':
        open = null;
        return const FakeResponse(200, {'data': {'hike': null}});
      default:
        tracks.add(b);
        return FakeResponse(200, {'data': {'hike': _hike}});
    }
  }
}

void main() {
  late _Server server;
  late MemoryStore store;
  late ProviderContainer c;

  ProviderContainer open() {
    final (api, _) = makeClient((r) => server(r));
    final x = ProviderContainer(overrides: [
      hikeDeviceProvider.overrideWithValue(FakeHikeDevice()),
      localStoreProvider.overrideWithValue(store),
      accountOwnerProvider.overrideWith(TestOwner.new),
      guardianRepositoryProvider.overrideWithValue(GuardianRepository(api)),
    ]);
    addTearDown(x.dispose);
    return x;
  }

  setUp(() {
    server = _Server();
    store = MemoryStore();
    c = open();
  });

  GuardianSessionController session() => c.read(guardianSessionProvider.notifier);
  GuardianSessionState state() => c.read(guardianSessionProvider);
  Future<void> begin() => session().start(expectedReturn: DateTime(2026, 11, 20, 18), guardianIds: [petro]);

  /// Старт без відповіді; людина все одно пішла.
  Future<void> goWithoutReply() async {
    c.read(hikeProvider.notifier).addPoint(50.45, 30.52);
    await c.read(hikeProvider.notifier).start(beforeStart: () async {
      await expectLater(begin(), throwsA(isA<ApiException>()));
      session().keepStarting();
      return true;
    });
  }

  test('відповідь загубилась — телефон підхоплює той самий похід, другого не створює', () async {
    server.loseReply = true;
    await goWithoutReply();
    expect(server.starts, 1);
    expect(state().active, isFalse);
    expect(state().pendingStart, isNotNull);

    server.loseReply = false;
    await session().sync();
    expect(state().hikeId, hikeId);
    expect(state().pendingStart, isNull);
    expect(server.starts, 1);
  });

  test('застосунок закрили під час старту: похід на телефоні не почався — на сервері закрито', () async {
    server.loseReply = true;
    c.read(hikeProvider.notifier).addPoint(50.45, 30.52);
    await expectLater(begin(), throwsA(isA<ApiException>()));
    c.dispose();

    server.loseReply = false;
    c = open();
    await session().restored;
    await session().sync();
    expect(server.open, isNull);
    expect(server.actions, ['start', 'finish']);
    expect(state().abandoned, isEmpty);
  });

  test('«Я вдома» до відповіді сервера — похід на сервері закрито, нового не створено', () async {
    server.loseReply = true;
    await goWithoutReply();
    await c.read(hikeProvider.notifier).finish();
    await session().finish();
    server.loseReply = false;
    await session().sync();
    await session().sync();
    expect(server.open, isNull);
    expect(server.starts, 1);
    expect(state().pendingStart, isNull);
    expect(state().abandoned, isEmpty);
  });

  test('відмовились і почали новий: старий закрито першим, новий із Наглядачем', () async {
    server.loseReply = true;
    await expectLater(begin(), throwsA(isA<ApiException>()));
    server.offline = true;
    await session().abandonStart();
    await session().sync();
    expect(state().abandoned, hasLength(1));

    server
      ..offline = false
      ..loseReply = false;
    await begin();
    expect(state().active, isTrue);
    expect(server.actions.take(3), ['start', 'finish', 'start']);
  });

  test('чужий або попередній похід на сервері не закриваємо', () async {
    server.offline = true;
    await expectLater(begin(), throwsA(isA<ApiException>()));
    await session().abandonStart();
    server
      ..offline = false
      ..open = 'other-phone';
    await session().sync();
    expect(server.open, 'other-phone');
    expect(server.actions, isEmpty);
  });

  test('сервер відмовив уже в поході — людина бачить, що Наглядача немає, і повторів немає', () async {
    server.offline = true;
    await goWithoutReply();
    server
      ..offline = false
      ..refuse = 403;
    await session().sync();
    expect(state().pendingStart, isNull);
    expect(state().startError, 'Наглядач не погодився');
    await session().sync();
    expect(server.actions, ['start']);
  });

  test('точна відмова під час старту нічого не лишає в очікуванні', () async {
    server.refuse = 403;
    await expectLater(begin(), throwsA(isA<ApiException>()));
    expect(state().pendingStart, isNull);
    expect(state().abandoned, isEmpty);
  });

  test('трек: з останньою точкою йде її вік, після перезапуску — ні', () async {
    addTearDown(() => HikeController.now = _realNow);
    var now = DateTime(2026, 11, 20, 10);
    HikeController.now = () => now;
    c.read(hikeProvider.notifier).addPoint(50.45, 30.52);
    await c.read(hikeProvider.notifier).start(beforeStart: () async {
      await begin();
      return true;
    });
    await session().sync();
    c.read(hikeProvider.notifier).debugPosition((lat: 50.45, lng: 30.52, t: now.add(const Duration(minutes: 10)), acc: 8));
    now = now.add(const Duration(seconds: 90));
    await session().sync();
    expect(server.tracks.last['points'], hasLength(1));
    expect(server.tracks.last['newest_age_s'], 90);
    await session().sync();
    expect(server.tracks.last.containsKey('newest_age_s'), isFalse, reason: 'нових точок немає');
  });
}

final _realNow = HikeController.now;
