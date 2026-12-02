import '../api/api_client.dart';
import '../models/shop.dart';

/// Магазин (`/v1-shop`) і «Спори» (`/v1-me?spores=1`). Баланс, ціни й покупки — лише на сервері.
class ShopRepository {
  ShopRepository(this._api);

  final ApiClient _api;

  Future<ShopOverview> shop() async => ShopOverview.fromJson(await _api.get('/v1-shop') as Map<String, dynamic>);

  /// Купити: сервер списує «спори» й одразу вибирає товар. Помилки — [ApiException] з поясненням
  /// (`not_enough_spores` — скільки бракує, `out_of_season`, `already_owned`).
  Future<ShopBuyResult> buy(String itemId) async =>
      ShopBuyResult.fromJson(await _api.post('/v1-shop', body: {'action': 'buy', 'item_id': itemId}) as Map<String, dynamic>);

  /// Вибрати куплене; [itemId] = null — стандартний вигляд.
  Future<void> equip(String kind, String? itemId) async {
    await _api.post('/v1-shop', body: {'action': 'equip', 'kind': kind, 'item_id': itemId});
  }

  Future<SporesOverview> spores() async =>
      SporesOverview.fromJson(await _api.get('/v1-me', query: {'spores': '1'}) as Map<String, dynamic>);
}
