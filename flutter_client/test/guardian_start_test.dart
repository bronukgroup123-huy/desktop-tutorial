// Старт походу з Наглядачем, коли відповідь сервера загубилась: похід на сервері не лишається без телефону
// (інакше Наглядач отримає хибну тривогу), а Наглядач — без походу.
import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_client/data/api/api_exception.dart';
import 'package:flutter_client/data/local/account_store.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/data/repositories/guardian_repository.dart';
import 'package:flutter_client/features/safety/guardian/guardian_session.dart';
import 'package:flutter_client/features/safety/hike/hike_clock.dart';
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
  final cancelled = <String>[];

  /// Запит виконано, а відповідь не дійшла.
  bool loseReply = false;
  bool offline = false;
  int? refuse;

  /// Номер пакета, який сервер уже врахував.
  int? seen;

  FakeResponse call(RequestOptions r) {
    if (offline) return const FakeResponse.offline();
    final reply = _do(r);
    return loseReply ? const FakeResponse.offline() : reply;
  }

  Map<String, dynamic> get _hike => {...ownerHike(), 'client_id': open, 'track_seq': seen};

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
        if (cancelled.contains(b['client_id'])) return const FakeResponse(409, {'error': 'start_cancelled'});
        if (open == null) starts++;
        open = b['client_id'] as String;
        return FakeResponse(200, {'data': {'hike': _hike}});
      case 'cancel_start':
        if (open == b['client_id']) open = null;
        cancelled.add(b['client_id'] as String);
        return const FakeResponse(200, {'data': {'hike': null}});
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
    expect(server.actions, ['start', 'cancel_start']);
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
    expect(server.actions.take(3), ['start', 'cancel_start', 'start']);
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
    expect(server.actions, ['cancel_start']);
    expect(server.cancelled, hasLength(1), reason: 'запит на старт міг бути ще в дорозі — він уже не створить похід');
    expect(state().abandoned, isEmpty);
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

  test('телефон не зберіг старт — на сервері походу немає, людина бачить причину', () async {
    store.full = true;
    await expectLater(begin(), throwsA(isA<ApiException>().having((e) => e.userMessage, 'текст', contains('не зберіг'))));
    expect(server.actions, isEmpty);
    expect(state().pendingStart, isNull);
  });

  test('під час запису на диск увійшов інший акаунт — від його імені похід не починається', () async {
    await session().restored;
    store.gate = Completer<void>();
    final starting = expectLater(begin(), throwsA(isA<ApiException>()));
    await pumpEventQueue();
    (c.read(accountOwnerProvider.notifier) as TestOwner).become('another-account');
    c.read(guardianSessionProvider);
    store.gate!.complete();
    await starting;
    expect(server.actions, isEmpty);
    expect(state().pendingStart, isNull);
  });

  test('під час читання батареї увійшов інший акаунт — точки попереднього не надсилаються', () async {
    final device = c.read(hikeDeviceProvider) as FakeHikeDevice;
    c.read(hikeProvider.notifier).addPoint(50.45, 30.52);
    await c.read(hikeProvider.notifier).start(beforeStart: () async {
      await begin();
      return true;
    });
    await session().sync();
    final before = server.tracks.length;
    device.batteryGate = Completer<void>();
    final syncing = session().sync();
    await pumpEventQueue();
    (c.read(accountOwnerProvider.notifier) as TestOwner).become('another-account');
    c.read(guardianSessionProvider);
    device.batteryGate!.complete();
    await syncing;
    expect(server.tracks, hasLength(before));
  });

  test('людина стоїть на місці: нових точок треку немає, а місце — свіже', () async {
    final t0 = DateTime(2026, 11, 20, 10);
    var now = t0;
    _fakeClock(() => now, () => now.difference(t0));
    c.read(hikeProvider.notifier).addPoint(50.45, 30.52);
    await c.read(hikeProvider.notifier).start(beforeStart: () async {
      await begin();
      return true;
    });
    c.read(hikeProvider.notifier).debugPosition((lat: 50.45, lng: 30.52, t: now, acc: 8));
    await session().sync(); // та, що почалася разом із походом
    await session().sync();
    now = now.add(const Duration(minutes: 40));
    c.read(hikeProvider.notifier).debugPosition((lat: 50.45001, lng: 30.52, t: now, acc: 6));
    final measured = now.toUtc().toIso8601String();
    now = now.add(const Duration(seconds: 30));
    // неточний вимір свіжим місцем не стає
    c.read(hikeProvider.notifier).debugPosition((lat: 50.46, lng: 30.52, t: now, acc: 500));
    await session().sync();
    expect(server.tracks.last['points'], isEmpty);
    expect(server.tracks.last['here'], {'lat': 50.45001, 'lng': 30.52, 't': measured, 'acc': 6.0, 'age_s': 30});
    // нового виміру немає — той самий час, а не «щойно»: за ним сервер упізнає той самий вимір
    now = now.add(const Duration(minutes: 1));
    await session().sync();
    expect(server.tracks.last['here'], {'lat': 50.45001, 'lng': 30.52, 't': measured, 'acc': 6.0, 'age_s': 90});
  });

  for (final shift in const [Duration(minutes: -10), Duration(hours: -1), Duration(hours: 1)]) {
    test('годинник телефону перевели ($shift): вік і час виміру не змінюються', () async {
      final t0 = DateTime(2026, 11, 20, 10);
      var passed = Duration.zero, moved = Duration.zero;
      _fakeClock(() => t0.add(passed + moved), () => passed);
      final hike = c.read(hikeProvider.notifier)..addPoint(50.45, 30.52);
      await hike.start(beforeStart: () async {
        await begin();
        return true;
      });
      await session().sync();
      hike.debugPosition((lat: 50.45, lng: 30.52, t: t0, acc: 8));
      // зв'язку немає; годинник перевели, нового виміру ще немає
      moved = shift;
      passed = const Duration(minutes: 15);
      await session().sync();
      final stale = server.tracks.last, utc = t0.toUtc();
      expect([stale['newest_age_s'], (stale['here'] as Map)['age_s'], (stale['here'] as Map)['t']], [900, 900, utc.toIso8601String()]);
      // новий вимір — за переведеним годинником, а в треку він на тій самій шкалі
      passed = const Duration(minutes: 20);
      hike.debugPosition((lat: 50.451, lng: 30.52, t: t0.add(passed + moved), acc: 8));
      expect(c.read(hikeProvider).track.last.t, t0.add(passed));
      await session().sync();
      expect([server.tracks.last['newest_age_s'], (server.tracks.last['here'] as Map)['t']], [0, utc.add(passed).toIso8601String()]);
    });
  }

  group('застосунок закрили посеред походу', () {
    final t0 = DateTime(2026, 11, 20, 10);
    late Duration passed, moved, booted;
    late String boot;

    HikeController hike() => c.read(hikeProvider.notifier);
    List<DateTime> times() => [for (final p in c.read(hikeProvider).track) p.t];
    Object? sentTimes() => [for (final p in server.tracks.last['points'] as List) DateTime.parse((p as Map)['t'] as String).toLocal()];
    void fix(double lat) => hike().debugPosition((lat: lat, lng: 30.52, t: t0.add(passed + moved), acc: 8));

    /// Дві точки: перша вже на сервері, друга — ні; потім застосунок закрито.
    Future<void> leave() async {
      passed = moved = booted = Duration.zero;
      boot = 'b1';
      _fakeClock(() => t0.add(passed + moved), () => passed - booted, () => boot);
      hike().addPoint(50.45, 30.52);
      await hike().start(beforeStart: () async {
        await begin();
        return true;
      });
      fix(50.45);
      await session().sync();
      await session().sync();
      passed = const Duration(minutes: 5);
      fix(50.451);
      c.dispose();
      await pumpEventQueue();
    }

    Future<void> reopen() async {
      c = open();
      c.read(guardianSessionProvider);
      await session().restored;
      await hike().restored;
      expect(c.read(hikeProvider).active, isTrue);
    }

    for (final shift in const [Duration.zero, Duration(minutes: -10), Duration(hours: -1), Duration(hours: 1)]) {
      test('годинник перевели ($shift) — вік відомий, а час точок незмінний', () async {
        await leave();
        passed = const Duration(minutes: 15);
        moved = shift;
        await reopen();
        await session().sync();
        final old = [t0, t0.add(const Duration(minutes: 5))];
        expect(times(), old);
        expect([sentTimes(), server.tracks.last['newest_age_s']], [[old.last], 600]);
        expect(server.tracks.last.containsKey('here'), isFalse, reason: 'нового виміру ще немає');
        passed = const Duration(minutes: 20);
        fix(50.452);
        await session().sync();
        expect(times(), [...old, t0.add(passed)]);
        expect([sentTimes(), server.tracks.last['newest_age_s']], [[t0.add(passed)], 0]);
        // і ще один перезапуск — та сама шкала
        c.dispose();
        await pumpEventQueue();
        passed = const Duration(minutes: 30);
        await reopen();
        fix(50.453);
        expect(times(), [...old, t0.add(const Duration(minutes: 20)), t0.add(passed)]);
      });
    }

    test('телефон перезавантажили: вік невідомий, доки немає нового виміру; час точок незмінний', () async {
      await leave();
      booted = const Duration(minutes: 14);
      boot = 'b2';
      passed = const Duration(minutes: 15);
      await reopen();
      await session().sync();
      expect(sentTimes(), [t0.add(const Duration(minutes: 5))]);
      expect(server.tracks.last.containsKey('newest_age_s'), isFalse);
      fix(50.452);
      expect(times().last, t0.add(passed));
      expect(hike().newestAge, Duration.zero);
    });

    test('перезавантажили й перевели годинник назад: новий вимір не стає давнішим за старі', () async {
      await leave();
      booted = const Duration(minutes: 14);
      boot = 'b2';
      passed = const Duration(minutes: 15);
      moved = const Duration(hours: -1);
      await reopen();
      passed = const Duration(minutes: 16);
      fix(50.452);
      final t = times();
      expect(t.take(2), [t0, t0.add(const Duration(minutes: 5))]);
      expect([t, t.last.isAfter(t[1]), t.last.isAfter(t0.add(passed))], [[...t]..sort(), true, false]);
      expect(hike().newestAge, Duration.zero);
    });

    test('похід, збережений попередньою версією (без відліку), відновлюється', () async {
      await leave();
      final key = store.data.keys.firstWhere((k) => k.startsWith('hike.'));
      for (final broken in [null, 'x', {'at': 'x'}]) {
        store.data[key] = {...store.data[key] as Map<String, dynamic>, 'clock': broken};
        passed = const Duration(minutes: 15);
        await reopen();
        expect([times(), hike().newestAge], [[t0, t0.add(const Duration(minutes: 5))], null]);
        c.dispose();
        await pumpEventQueue();
      }
      c = open();
    });
  });

  test('час від увімкнення недоступний — давній вік не вигадуємо', () async {
    final t0 = DateTime(2026, 11, 20, 10);
    var now = t0;
    _fakeClock(() => now, () => null);
    final hike = c.read(hikeProvider.notifier)..addPoint(50.45, 30.52);
    await hike.start();
    hike.debugPosition((lat: 50.45, lng: 30.52, t: now, acc: 8));
    now = now.add(const Duration(seconds: 20));
    expect([hike.newestAge, hike.currentFix?.age], [const Duration(seconds: 20), const Duration(seconds: 20)]);
    now = now.add(const Duration(minutes: 5));
    expect([hike.newestAge, hike.currentFix], [null, null]);
  });

  test('понад 500 точок без зв\'язку: вік — кожного пакета свій', () async {
    final t0 = DateTime(2026, 11, 20, 10);
    var passed = Duration.zero;
    _fakeClock(() => t0.add(passed), () => passed);
    final hike = c.read(hikeProvider.notifier)..addPoint(50.45, 30.52);
    await hike.start(beforeStart: () async {
      await begin();
      return true;
    });
    await session().sync();
    for (var i = 0; i < 510; i++) {
      passed = Duration(seconds: 60 * i);
      hike.debugPosition((lat: 50.45 + i * 0.0002, lng: 30.52, t: t0.add(passed), acc: 8));
    }
    await session().sync();
    expect([(server.tracks.last['points'] as List).length, server.tracks.last['newest_age_s']], [500, 600]);
    await session().sync();
    expect([(server.tracks.last['points'] as List).length, server.tracks.last['newest_age_s']], [10, 0]);
  });

  test('час виміру від супутника переведення годинника не змінює', () async {
    final t0 = DateTime(2026, 11, 20, 10);
    var passed = Duration.zero, moved = Duration.zero;
    // годинник телефону поспішав на годину, потім його виправили
    _fakeClock(() => t0.add(const Duration(hours: 1) + passed + moved), () => passed);
    final hike = c.read(hikeProvider.notifier)..addPoint(50.45, 30.52);
    await hike.start();
    hike.debugPosition((lat: 50.45, lng: 30.52, t: t0, acc: 8));
    passed = const Duration(minutes: 5);
    moved = const Duration(hours: -1);
    hike.debugPosition((lat: 50.451, lng: 30.52, t: t0.add(passed), acc: 8));
    expect([for (final p in c.read(hikeProvider).track) p.t], [t0, t0.add(passed)]);
    expect(hike.newestAge, Duration.zero);
  });

  test('час від увімкнення телефону читається й іде вперед', () async {
    final a = bootTime();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final d = bootTime()! - a!;
    expect(d, greaterThanOrEqualTo(const Duration(milliseconds: 19)));
    expect(d, lessThan(const Duration(seconds: 10)));
    expect(bootId(), isNotNull);
    expect(bootId(), bootId());
  });

  test('точки, вік і місце — один знімок: нова точка, доки читали батарею, нічого не псує', () async {
    final t0 = DateTime(2026, 11, 20, 10);
    var now = t0;
    _fakeClock(() => now, () => now.difference(t0));
    final hike = c.read(hikeProvider.notifier)..addPoint(50.45, 30.52);
    await hike.start(beforeStart: () async {
      await begin();
      return true;
    });
    await session().sync();
    hike.debugPosition((lat: 50.45, lng: 30.52, t: now, acc: 8));
    now = now.add(const Duration(minutes: 5));
    final device = (c.read(hikeDeviceProvider) as FakeHikeDevice)..batteryGate = Completer<void>();
    final syncing = session().sync();
    await Future<void>.delayed(Duration.zero);
    hike.debugPosition((lat: 50.46, lng: 30.52, t: now, acc: 8));
    device.batteryGate!.complete();
    await syncing;
    final sent = server.tracks.last;
    expect([for (final p in sent['points'] as List) (p as Map)['lat']], [50.45, 50.46]);
    expect([sent['newest_age_s'], (sent['here'] as Map)['lat'], (sent['here'] as Map)['age_s']], [0, 50.46, 0]);
  });

  test('номер пакета щоразу більший — і після перезапуску, і коли годинник телефону перевели назад', () async {
    c.read(hikeProvider.notifier).addPoint(50.45, 30.52);
    await c.read(hikeProvider.notifier).start(beforeStart: () async {
      await begin();
      return true;
    });
    await session().sync();
    await session().sync();
    c = open();
    c.read(guardianSessionProvider);
    await session().restored;
    await session().sync();
    // сервер уже бачив значно більший номер: наступний — після нього
    server.seen = 9000000000000;
    await session().sync();
    await session().sync();
    final seqs = [for (final t in server.tracks) t['seq'] as int];
    expect(seqs, [...seqs]..sort());
    expect(seqs.toSet(), hasLength(seqs.length));
    expect(seqs.last, 9000000000001);
  });

  test('трек: з останньою точкою йде її вік, після перезапуску — ні', () async {
    final t0 = DateTime(2026, 11, 20, 10);
    var now = t0;
    _fakeClock(() => now, () => now.difference(t0));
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

/// Годинник телефону й час від його увімкнення, який переведення годинника не змінює.
void _fakeClock(DateTime Function() wall, Duration? Function() boot, [String? Function() number = bootId]) {
  addTearDown(() {
    HikeController.now = _realNow;
    HikeController.boot = bootTime;
    HikeController.bootNumber = bootId;
  });
  HikeController.now = wall;
  HikeController.boot = boot;
  HikeController.bootNumber = number;
}
