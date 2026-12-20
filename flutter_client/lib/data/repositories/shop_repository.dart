import '../api/api_client.dart';
import '../local/local_store.dart';
import '../local/offline_cache.dart';
import '../models/shop.dart';

/// Магазин (`/v1-shop`) і «Спори» (`/v1-me?spores=1`). Баланс, ціни й покупки — лише на сервері.
///
/// Швидкість (PERF, PO 2026-12-11): остання відповідь магазину зберігається на телефоні
/// ([store], окремо для кожного акаунта), тож магазин відкривається одразу з неї, а свіжі
/// дані підтягуються у фоні. Після покупки чи вибору збережене стирається — старий стан
/// не з'явиться навіть на мить.
class ShopRepository {
  ShopRepository(this._api, {LocalStore? store, String? Function()? userId, OfflineCache? cache})
      : _store = store,
        _scopes = cache ?? OfflineCache(null, () => userId?.call()),
        _cache = cache;

  /// Без інтернету — останній огляд «Спор» (PO 2026-12-20).
  final OfflineCache? _cache;

  final ApiClient _api;
  final LocalStore? _store;
  final OfflineCache _scopes;
  int _revision = 0;

  static const _prefix = 'shop_';

  String? _key(OfflineCacheScope scope) {
    final id = scope.userId;
    return id == null || id.isEmpty ? null : '$_prefix${id.toLowerCase()}';
  }

  /// Збережений на телефоні магазин цього акаунта або null (немає, інший акаунт, збій читання).
  Future<ShopOverview?> cachedShop() async {
    final scope = _scopes.captureSession();
    final revision = _revision;
    final key = _key(scope);
    if (key == null || _store == null) return null;
    try {
      final entry = await _store.read(key);
      if (!scope.isCurrent() || revision != _revision) return null;
      final data = entry?.data;
      return data is Map<String, dynamic> ? ShopOverview.fromJson(data) : null;
    } catch (_) {
      return null;
    }
  }

  Future<ShopOverview> shop() async {
    final scope = _scopes.captureSession();
    final revision = _revision;
    final key = _key(scope);
    bool canCommit() => scope.isCurrent() && revision == _revision;
    return scope.run(() async {
      final data = await _api.get('/v1-shop') as Map<String, dynamic>;
      scope.requireCurrent();
      final overview = ShopOverview.fromJson(data);
      if (key != null && canCommit()) {
        try {
          await _store?.writeIf(key, data, canCommit: canCommit);
        } catch (_) {
          // Кеш — лише прискорення: збій запису не заважає магазину.
        }
      }
      return overview;
    });
  }

  /// Стерти збережений магазин (після покупки / вибору, «потягнути вниз» — щоб чекати свіжий).
  Future<void> forgetCached() async {
    _revision++;
    try {
      await _store?.deleteByPrefix(_prefix);
    } catch (_) {}
  }

  /// Купити: сервер списує «спори» й одразу вибирає товар. Помилки — [ApiException] з поясненням
  /// (`not_enough_spores` — скільки бракує, `out_of_season`, `already_owned`).
  Future<ShopBuyResult> buy(String itemId) async {
    final scope = _scopes.captureSession();
    await forgetCached();
    scope.requireCurrent();
    return ShopBuyResult.fromJson(await _api.post('/v1-shop', body: {'action': 'buy', 'item_id': itemId}) as Map<String, dynamic>);
  }

  /// Вибрати куплене; [itemId] = null — стандартний вигляд.
  Future<void> equip(String kind, String? itemId) async {
    final scope = _scopes.captureSession();
    await forgetCached();
    scope.requireCurrent();
    await _api.post('/v1-shop', body: {'action': 'equip', 'kind': kind, 'item_id': itemId});
  }

  Future<SporesOverview> spores() {
    Future<Object?> get() => _api.get('/v1-me', query: {'spores': '1'});
    SporesOverview parse(Object? r) => SporesOverview.fromJson(r as Map<String, dynamic>);
    return _cache == null ? get().then(parse) : _cache.fetch('spores', get, parse);
  }
}
