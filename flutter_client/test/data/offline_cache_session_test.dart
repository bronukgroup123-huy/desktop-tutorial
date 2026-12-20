import 'dart:async';
import 'dart:io';

import 'package:flutter_client/data/api/api_exception.dart';
import 'package:flutter_client/data/local/local_store.dart';
import 'package:flutter_client/data/local/offline_cache.dart';
import 'package:flutter_test/flutter_test.dart';

class _PausedReadStore extends LocalStore {
  _PausedReadStore(super.dir);
  final entered = Completer<void>();
  final resume = Completer<void>();

  @override
  Future<StoredEntry?> read(String key) async {
    final entry = await super.read(key);
    entered.complete();
    await resume.future;
    return entry;
  }
}

class _PausedWriteStore extends LocalStore {
  _PausedWriteStore(super.dir);
  final entered = Completer<void>();
  final resume = Completer<void>();

  @override
  Future<void> writeIf(
    String key,
    Object? data, {
    required bool Function() canCommit,
  }) async {
    entered.complete();
    await resume.future;
    await super.writeIf(key, data, canCommit: canCommit);
  }
}

void main() {
  late Directory dir;
  late LocalStore store;
  late String uid;
  late Object session;
  late OfflineCache cache;

  OfflineCache makeCache(LocalStore local) =>
      OfflineCache(local, () => uid, session: () => session);

  const name = 'friends';
  final key = OfflineCache.keyOf(name);
  final stale = throwsA(
    isA<ApiException>().having((e) => e.code, 'code', 'session_changed'),
  );
  String parse(Object? raw) => raw as String;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('offline-session-');
    store = LocalStore(dir);
    uid = 'test-account-one';
    session = Object();
    cache = makeCache(store);
  });

  tearDown(() => dir.deleteSync(recursive: true));

  test('previous-session result cannot replace current cached data', () async {
    final response = Completer<Object?>();
    final prior = cache.fetch(name, () => response.future, parse);
    final check = expectLater(prior, stale);
    uid = 'test-account-two';
    session = Object();
    await cache.fetch(name, () async => 'current', parse);
    response.complete('previous');
    await check;
    final saved = await store.read(key);
    expect(saved!.data, {'user_id': uid, 'data': 'current'});
  });

  test('same account with a new session rejects the previous result', () async {
    final response = Completer<Object?>();
    final prior = cache.fetch(name, () => response.future, parse);
    final check = expectLater(prior, stale);
    session = Object();
    response.complete('previous');
    await check;
    expect(await store.read(key), isNull);
  });

  test(
    'account change after a cached read starts discards its result',
    () async {
      final paused = _PausedReadStore(dir);
      await store.write(key, {'user_id': uid, 'data': 'saved'});
      final prior = makeCache(paused).fetch(
        name,
        () async => throw const ApiException(code: ApiException.networkError),
        parse,
      );
      final check = expectLater(prior, stale);
      await paused.entered.future;
      uid = 'test-account-two';
      session = Object();
      paused.resume.complete();
      await check;
    },
  );

  test('clearing cache invalidates an in-flight write', () async {
    final paused = _PausedWriteStore(dir);
    final cache = makeCache(paused);
    final prior = cache.fetch(name, () async => 'previous', parse);
    final check = expectLater(prior, stale);
    await paused.entered.future;
    await cache.clear();
    paused.resume.complete();
    await check;
    expect(await store.read(key), isNull);
  });

  test(
    'guard is checked at atomic file replacement, not only at start',
    () async {
      var checks = 0;
      await store.write(key, 'last valid');
      await store.writeIf(key, 'discarded', canCommit: () => ++checks < 3);
      expect(checks, 3);
      expect((await store.read(key))!.data, 'last valid');
      expect(await dir.list().length, 1);
    },
  );
}
