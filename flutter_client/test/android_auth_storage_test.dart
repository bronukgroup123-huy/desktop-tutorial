import 'dart:async';

import 'package:flutter_client/core/android_auth_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _url = 'https://test-project.supabase.co';
const _session = 'sb-test-project-auth-token';
const _verifier = 'supabase.auth.token-code-verifier';
const _guest = '{"user":{"id":"test-guest","is_anonymous":true}}';
const _account = '{"user":{"id":"test-account","is_anonymous":false}}';

class _Stores {
  final legacy = <String, String>{};
  final secure = <String, String>{};
  bool writeFails = false;
  bool readFails = false;
  bool legacyRemovalFails = false;
  bool discardWrites = false;
  Completer<void>? blockWrite;

  Future<T> _withFailure<T>(T Function() operation, {bool fail = false}) async {
    if (fail) throw StateError('test-store failure');
    return operation();
  }

  Future<bool> _removeLegacy(String key) async {
    if (legacyRemovalFails) return false;
    legacy.remove(key);
    return true;
  }

  Future<void> _write(String key, String value) async {
    if (writeFails) throw StateError('test-write failure');
    if (discardWrites) return;
    await blockWrite?.future;
    secure[key] = value;
  }

  Future<void> _delete(String key) async {
    secure.remove(key);
  }

  // Simulate a new startup while retaining both stores.
  Future<FlutterAuthClientOptions> boot() => buildAndroidAuthOptions(
    supabaseUrl: _url,
    readLegacy: (key) => legacy[key],
    removeLegacy: _removeLegacy,
    readSecure: (key) => _withFailure(() => secure[key], fail: readFails),
    writeSecure: _write,
    removeSecure: _delete,
  );
}

void main() {
  for (final value in [_guest, _account]) {
    test(
      'migrates the exact ${value == _guest ? "guest" : "account"} session',
      () async {
        final stores = _Stores();
        stores.legacy[_session] = value;
        stores.legacy['theme'] = 'forest';
        stores.legacy['sb-other-project-auth-token'] = 'another session';

        final first = await stores.boot();
        expect(await first.localStorage!.accessToken(), value);
        expect(stores.secure[_session], value);
        expect(stores.legacy[_session], value);

        final second = await stores.boot();
        expect(await second.localStorage!.accessToken(), value);
        expect(stores.legacy, {
          'theme': 'forest',
          'sb-other-project-auth-token': 'another session',
        });
      },
    );
  }

  test(
    'keeps an in-flight OAuth verifier and removes both copies on use',
    () async {
      final stores = _Stores();
      stores.legacy[_verifier] = 'test-verifier/linkIdentity';
      final options = await stores.boot();
      final pkce = options.pkceAsyncStorage!;
      expect(await pkce.getItem(key: _verifier), 'test-verifier/linkIdentity');
      await pkce.removeItem(key: _verifier);
      final next = await stores.boot();
      expect(await next.pkceAsyncStorage!.getItem(key: _verifier), isNull);
      expect(stores.legacy[_verifier], isNull);
    },
  );

  test(
    'a new OAuth attempt replaces a previous verifier without plaintext',
    () async {
      final stores = _Stores();
      stores.legacy[_verifier] = 'previous-verifier';
      final options = await stores.boot();
      await options.pkceAsyncStorage!.setItem(
        key: _verifier,
        value: 'new-verifier',
      );
      expect(stores.legacy[_verifier], isNull);
      expect(stores.secure[_verifier], 'new-verifier');
    },
  );

  test(
    'secure session wins over stale legacy after an interrupted cleanup',
    () async {
      final stores = _Stores();
      stores.legacy[_session] = _guest;
      stores.secure[_session] = _account;
      final options = await stores.boot();
      expect(await options.localStorage!.accessToken(), _account);
      expect(stores.legacy[_session], isNull);
    },
  );

  test(
    'a failed secure write preserves the old session for a later attempt',
    () async {
      final stores = _Stores()..writeFails = true;
      stores.legacy[_session] = _guest;
      await expectLater(
        stores.boot(),
        throwsA(isA<AndroidAuthStorageException>()),
      );
      expect(stores.legacy[_session], _guest);
      stores.writeFails = false;
      expect(await (await stores.boot()).localStorage!.accessToken(), _guest);
    },
  );

  test('write readback mismatch does not discard the legacy session', () async {
    final stores = _Stores()..discardWrites = true;
    stores.legacy[_session] = _guest;
    await expectLater(
      stores.boot(),
      throwsA(isA<AndroidAuthStorageException>()),
    );
    expect(stores.legacy[_session], _guest);
  });

  test(
    'unreadable secure storage is not treated as a signed-out install',
    () async {
      final stores = _Stores()..readFails = true;
      stores.legacy[_session] = _guest;
      await expectLater(
        stores.boot(),
        throwsA(isA<AndroidAuthStorageException>()),
      );
      expect(stores.legacy[_session], _guest);
    },
  );

  test('failed legacy removal preserves the verified secure copy', () async {
    final stores = _Stores()..legacyRemovalFails = true;
    stores.legacy[_session] = _guest;
    stores.secure[_session] = _guest;
    await expectLater(
      stores.boot(),
      throwsA(isA<AndroidAuthStorageException>()),
    );
    expect(stores.secure[_session], _guest);
    stores.legacyRemovalFails = false;
    expect(await (await stores.boot()).localStorage!.accessToken(), _guest);
    expect(stores.legacy[_session], isNull);
  });

  test(
    'retries migration if the first secure write did not survive process death',
    () async {
      final stores = _Stores();
      stores.legacy[_session] = _guest;
      await stores.boot();
      stores.secure.clear();
      final next = await stores.boot();
      expect(await next.localStorage!.accessToken(), _guest);
      expect(stores.legacy[_session], _guest);
    },
  );

  test('new sessions only write to secure storage', () async {
    final stores = _Stores();
    final options = await stores.boot();
    await options.localStorage!.persistSession(_account);
    expect(stores.secure[_session], _account);
    expect(stores.legacy, isEmpty);
  });

  test('logout before second startup removes both copies', () async {
    final stores = _Stores();
    stores.legacy[_session] = _guest;
    final options = await stores.boot();
    await options.localStorage!.removePersistedSession();
    final next = await stores.boot();
    expect(await next.localStorage!.hasAccessToken(), isFalse);
    expect(stores.legacy[_session], isNull);
  });

  test(
    'logout ordered after a pending refresh does not resurrect a session',
    () async {
      final stores = _Stores();
      final options = await stores.boot();
      final session = options.localStorage!;
      final gate = Completer<void>();
      stores.blockWrite = gate;
      final refresh = session.persistSession(_account);
      final logout = session.removePersistedSession();
      gate.complete();
      await Future.wait([refresh, logout]);
      expect(await session.accessToken(), isNull);
    },
  );
}
