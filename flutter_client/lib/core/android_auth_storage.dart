import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Used at startup to avoid treating an unreadable store as a signed-out user.
class AndroidAuthStorageException implements Exception {
  const AndroidAuthStorageException();

  @override
  String toString() => 'Could not access Android authentication storage.';
}

/// Swap only Android's Supabase credentials; never move unrelated preferences.
Future<FlutterAuthClientOptions> authOptionsForPlatform(
  String supabaseUrl,
) async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
    return const FlutterAuthClientOptions();
  }

  try {
    const secure = FlutterSecureStorage(
      aOptions: AndroidOptions(
        storageNamespace: 'mushroom_radar_auth',
        resetOnError: false,
      ),
    );
    final legacy = await SharedPreferences.getInstance();
    return await buildAndroidAuthOptions(
      supabaseUrl: supabaseUrl,
      readLegacy: (key) => legacy.getString(key),
      removeLegacy: legacy.remove,
      readSecure: (key) => secure.read(key: key),
      writeSecure: (key, value) => secure.write(key: key, value: value),
      removeSecure: (key) => secure.delete(key: key),
    );
  } catch (_) {
    throw const AndroidAuthStorageException();
  }
}

@visibleForTesting
Future<FlutterAuthClientOptions> buildAndroidAuthOptions({
  required String supabaseUrl,
  required String? Function(String key) readLegacy,
  required Future<bool> Function(String key) removeLegacy,
  required Future<String?> Function(String key) readSecure,
  required Future<void> Function(String key, String value) writeSecure,
  required Future<void> Function(String key) removeSecure,
}) async {
  // Match the pinned Supabase Flutter/GoTrue legacy keys. Preserve the exact
  // serialized values (including the identity and the PKCE callback state).
  final sessionKey =
      'sb-${Uri.parse(supabaseUrl).host.split('.').first}-auth-token';
  final store = _AuthStore(
    readLegacy: readLegacy,
    removeLegacy: removeLegacy,
    readSecure: readSecure,
    writeSecure: writeSecure,
    removeSecure: removeSecure,
  );
  await store.prepare([sessionKey, 'supabase.auth.token-code-verifier']);
  return FlutterAuthClientOptions(
    localStorage: _AndroidSessionStorage(store, sessionKey),
    pkceAsyncStorage: _AndroidPkceStorage(store),
  );
}

class _AuthStore {
  _AuthStore({
    required this.readLegacy,
    required this.removeLegacy,
    required this.readSecure,
    required this.writeSecure,
    required this.removeSecure,
  });

  final String? Function(String key) readLegacy;
  final Future<bool> Function(String key) removeLegacy;
  final Future<String?> Function(String key) readSecure;
  final Future<void> Function(String key, String value) writeSecure;
  final Future<void> Function(String key) removeSecure;
  Future<void> _tail = Future<void>.value();

  Future<T> _serial<T>(Future<T> Function() operation) {
    final result = _tail.then((_) async {
      try {
        return await operation();
      } catch (_) {
        // The plugin/SDK may include details in errors. Let callers see only
        // a safe message; do not log or embed credentials in exceptions.
        throw const AndroidAuthStorageException();
      }
    });
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return result;
  }

  Future<void> prepare(List<String> keys) => _serial(() async {
    for (final key in keys) {
      final current = await readSecure(
        key,
      ); // also probe the store on fresh installs
      if (readLegacy(key) case final oldValue?) {
        if (current == null) {
          await writeSecure(key, oldValue);
          if (await readSecure(key) != oldValue) {
            throw const AndroidAuthStorageException();
          }
          // The plugin schedules the disk write asynchronously. Do not erase
          // the only known durable copy on the same launch; finish cleanup
          // when a later launch can read secure storage again.
        } else {
          await _clearLegacy(key);
        }
      }
    }
  });

  Future<void> _clearLegacy(String key) async {
    if (readLegacy(key) != null && !await removeLegacy(key)) {
      throw const AndroidAuthStorageException();
    }
  }

  Future<String?> get(String key) => _serial(() => readSecure(key));

  Future<void> set(String key, String value, {bool replacesVerifier = false}) =>
      _serial(() async {
        // A fresh OAuth attempt must never recover an older verifier.
        if (replacesVerifier) await _clearLegacy(key);
        await writeSecure(key, value);
      });

  Future<void> remove(String key) => _serial(() async {
    // Logout/callback must clear both stores, even before first-launch cleanup.
    await _clearLegacy(key);
    await removeSecure(key);
  });
}

class _AndroidSessionStorage extends LocalStorage {
  const _AndroidSessionStorage(this.store, this.key);

  final _AuthStore store;
  final String key;

  @override
  Future<void> initialize() async {} // prepared before the SDK handles auth events
  @override
  Future<bool> hasAccessToken() async => await accessToken() != null;
  @override
  Future<String?> accessToken() => store.get(key);
  @override
  Future<void> persistSession(String persistSessionString) =>
      store.set(key, persistSessionString);
  @override
  Future<void> removePersistedSession() => store.remove(key);
}

class _AndroidPkceStorage extends GotrueAsyncStorage {
  _AndroidPkceStorage(this.store);

  final _AuthStore store;

  @override
  Future<String?> getItem({required String key}) => store.get(key);
  @override
  Future<void> setItem({required String key, required String value}) =>
      store.set(key, value, replacesVerifier: true);
  @override
  Future<void> removeItem({required String key}) => store.remove(key);
}
