import '../api/api_exception.dart';
import 'local_store.dart';

/// Остання відповідь сервера на телефоні — щоб розділи працювали без інтернету
/// (PO 2026-12-20: «вкладки навчання, друзі, точки від друзів … не працюють без інтернету»).
///
/// Є зв'язок — свіжі дані з сервера (і зберегти). Немає зв'язку — останні збережені дані
/// цього ж акаунта. Будь-яка інша помилка сервера — як і була (кеш не приховує відмов).
/// Записи позначені UUID користувача: чужий акаунт на тому ж телефоні їх не побачить.
class OfflineCache {
  OfflineCache(this._store, this._userId);

  final LocalStore? _store;
  final String? Function() _userId;

  static const prefix = 'offline_';
  static final _unsafe = RegExp(r'[^a-z0-9_.:-]');

  /// Ключ сховища для [name] (лише безпечні символи — це ім'я файлу).
  static String keyOf(String name) => '$prefix${name.toLowerCase().replaceAll(_unsafe, '_')}';

  /// [get] — запит до сервера, [parse] — розбір відповіді (спершу розбираємо — биті дані не зберігаємо).
  Future<T> fetch<T>(String name, Future<Object?> Function() get, T Function(Object? raw) parse) async {
    final Object? raw;
    try {
      raw = await get();
    } on ApiException catch (e) {
      if (!e.isNetworkError) rethrow;
      final saved = await _read(name, parse);
      if (saved == null) rethrow;
      return saved.$1;
    }
    final value = parse(raw);
    await _write(name, raw);
    return value;
  }

  /// Забути збережене (вихід з акаунта, видалення акаунта).
  Future<void> clear() async {
    try {
      await _store?.deleteByPrefix(prefix);
    } catch (_) {}
  }

  Future<void> _write(String name, Object? raw) async {
    final uid = _userId();
    if (_store == null || uid == null || uid.isEmpty) return;
    try {
      await _store.write(keyOf(name), {'user_id': uid, 'data': raw});
    } catch (_) {
      // кеш — лише запасний варіант: збій запису не заважає екрану
    }
  }

  Future<(T,)?> _read<T>(String name, T Function(Object? raw) parse) async {
    final uid = _userId();
    if (_store == null || uid == null || uid.isEmpty) return null;
    try {
      final data = (await _store.read(keyOf(name)))?.data;
      if (data is! Map || data['user_id'] != uid) return null;
      return (parse(data['data']),);
    } catch (_) {
      return null; // формат змінився чи файл пошкоджено — як без кешу
    }
  }
}
