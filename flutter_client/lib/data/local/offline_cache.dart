import '../api/api_exception.dart';
import 'local_store.dart';

/// Остання відповідь сервера на телефоні — щоб розділи працювали без інтернету
/// (PO 2026-12-20: «вкладки навчання, друзі, точки від друзів … не працюють без інтернету»).
///
/// Є зв'язок — свіжі дані з сервера (і зберегти). Немає зв'язку — останні збережені дані
/// цього ж акаунта. Будь-яка інша помилка сервера — як і була (кеш не приховує відмов).
/// Записи позначені UUID користувача: чужий акаунт на тому ж телефоні їх не побачить.
class OfflineCache {
  OfflineCache(this._store, this._userId, {Object? Function()? session})
    : _session = session ?? _userId;

  final LocalStore? _store;
  final String? Function() _userId;
  final Object? Function() _session;
  int _generation = 0;

  /// Invalidate in-flight work without changing the cache files.
  void invalidateSession() => _generation++;

  /// Capture once, before any asynchronous work tied to this account.
  OfflineCacheScope captureSession() {
    final uid = _userId();
    final session = _session();
    final generation = _generation;
    return OfflineCacheScope._(uid, () =>
        generation == _generation && uid == _userId() && session == _session());
  }

  static const prefix = 'offline_';
  static final _unsafe = RegExp(r'[^a-z0-9_.:-]');

  /// Ключ сховища для [name] (лише безпечні символи — це ім'я файлу).
  static String keyOf(String name) =>
      '$prefix${name.toLowerCase().replaceAll(_unsafe, '_')}';

  /// [get] — запит до сервера, [parse] — розбір відповіді (спершу розбираємо — биті дані не зберігаємо).
  Future<T> fetch<T>(
    String name,
    Future<Object?> Function() get,
    T Function(Object? raw) parse,
  ) async {
    final scope = captureSession();
    final uid = scope.userId;
    final isCurrent = scope.isCurrent;

    final Object? raw;
    try {
      raw = await get();
    } catch (e) {
      scope.requireCurrent();
      if (e is! ApiException || !e.isNetworkError) rethrow;
      final saved = await _read(name, uid, parse, isCurrent);
      scope.requireCurrent();
      if (saved == null) rethrow;
      return saved.$1;
    }
    scope.requireCurrent();
    final value = parse(raw);
    await _write(name, uid, raw, isCurrent);
    scope.requireCurrent();
    return value;
  }

  /// Забути збережене (вихід з акаунта, видалення акаунта).
  Future<void> clear() async {
    invalidateSession();
    try {
      await _store?.deleteByPrefix(prefix);
    } catch (_) {}
  }

  Future<void> _write(
    String name,
    String? uid,
    Object? raw,
    bool Function() isCurrent,
  ) async {
    if (_store == null || uid == null || uid.isEmpty || !isCurrent()) return;
    try {
      await _store.writeIf(keyOf(name), {
        'user_id': uid,
        'data': raw,
      }, canCommit: isCurrent);
    } catch (_) {
      // кеш — лише запасний варіант: збій запису не заважає екрану
    }
  }

  Future<(T,)?> _read<T>(
    String name,
    String? uid,
    T Function(Object? raw) parse,
    bool Function() isCurrent,
  ) async {
    if (_store == null || uid == null || uid.isEmpty) return null;
    try {
      final data = (await _store.read(keyOf(name)))?.data;
      if (!isCurrent() || data is! Map || data['user_id'] != uid) return null;
      return (parse(data['data']),);
    } catch (_) {
      return null; // формат змінився чи файл пошкоджено — як без кешу
    }
  }
}

/// A caller-owned scope for older cache formats that must stay readable.
class OfflineCacheScope {
  OfflineCacheScope._(this.userId, this.isCurrent);
  final String? userId;
  final bool Function() isCurrent;

  void requireCurrent() {
    if (!isCurrent()) {
      throw const ApiException(
        code: 'session_changed',
        serverMessage: 'Сесію змінено. Оновіть екран і спробуйте ще раз.',
      );
    }
  }

  Future<T> run<T>(Future<T> Function() operation) async {
    requireCurrent();
    try {
      final result = await operation();
      requireCurrent();
      return result;
    } catch (_) {
      requireCurrent();
      rethrow;
    }
  }
}
