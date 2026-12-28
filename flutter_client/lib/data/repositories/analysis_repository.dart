import 'package:latlong2/latlong.dart';

import '../api/api_client.dart';
import '../api/api_exception.dart';
import '../local/local_store.dart';
import '../models/analysis.dart';
import '../models/trip_feedback.dart';

/// Машинний прогноз — аналіз ділянки (`/v1-analysis`, ADR-015).
///
/// Ділянку не пересувають (ADR-015 §15.4): її створюють у вільний слот
/// ([createArea]), повторно аналізують ([analyzeArea]) або видаляють ([deleteArea]).
/// Які розміри доступні, чи можна створити ще одну і скільки аналізів лишилось —
/// вирішує сервер; клієнт лише показує.
class AnalysisRepository {
  AnalysisRepository(this._api, [this._store]);

  final ApiClient _api;

  /// Офлайн-копія ділянок і їхніх останніх результатів (вкладка «Прогноз» без мережі).
  final LocalStore? _store;

  static String cacheKey(String userId) => 'analysis_overview_$userId';

  /// Ділянки й доступи. Без інтернету — збережена копія з [AnalysisOverview.offlineSince].
  Future<AnalysisOverview> fetchOverview({String? userId}) async {
    final key = userId == null ? null : cacheKey(userId);
    try {
      final data = await _api.get('/v1-analysis') as Map<String, dynamic>;
      final overview = AnalysisOverview.fromJson(data);
      if (key != null) await _store?.write(key, data);
      return overview;
    } on ApiException catch (e) {
      if (!e.isNetworkError || key == null) rethrow;
      final cached = await _store?.read(key);
      if (cached?.data is! Map<String, dynamic>) rethrow;
      return AnalysisOverview.fromJson(cached!.data as Map<String, dynamic>, offlineSince: cached.savedAt);
    }
  }

  /// Нова ділянка [sizeKm]×[sizeKm] км з центром у [center] + перший аналіз.
  /// [forest] — ліс у квадраті з полігонів на карті (сервер має не всі області).
  /// Вільного місця немає → `409 area_limit_reached` з поясненням.
  Future<AnalysisResult> createArea({
    required LatLng center,
    required int sizeKm,
    Map<String, dynamic>? forest,
  }) async =>
      AnalysisResult.fromJson(await _api.post('/v1-analysis', body: {
        'lat': center.latitude,
        'lng': center.longitude,
        'size_km': sizeKm,
        if (forest != null) 'forest': forest,
      }) as Map<String, dynamic>);

  /// Повторний аналіз збереженої ділянки (той самий центр і розмір).
  Future<AnalysisResult> analyzeArea(String areaId, {Map<String, dynamic>? forest}) async =>
      AnalysisResult.fromJson(await _api.post('/v1-analysis', body: {
        'area_id': areaId,
        if (forest != null) 'forest': forest,
      }) as Map<String, dynamic>);

  /// Завжди свіжа серверна перевірка Pro; без локального кешу.
  Future<ExtendedAreaWeather> extendedWeather(String areaId) async =>
      ExtendedAreaWeather.fromJson(await _api.get('/v1-analysis/areas/$areaId/extended-weather') as Map<String,dynamic>);

  Future<AreaComparison> compareAreas(List<String> ids, String date, String requestId,
      {Map<String, dynamic>? forests}) async =>
      AreaComparison.fromJson(await _api.post('/v1-analysis/compare', body: {
        'area_ids': ids,
        'date': date,
        'request_id': requestId,
        if (forests != null) 'forests': forests,
      }) as Map<String, dynamic>);

  /// Щоденне оновлення збереженої ділянки — без списання аналізу (раз на добу або коли
  /// результат старої версії). `null` — уже оновлено сьогодні (`409 already_fresh`).
  Future<AnalysisResult?> dailyRefresh(String areaId, {Map<String, dynamic>? forest}) async {
    try {
      return AnalysisResult.fromJson(await _api.post('/v1-analysis', body: {
        'area_id': areaId,
        'refresh': 'daily',
        if (forest != null) 'forest': forest,
      }) as Map<String, dynamic>);
    } on ApiException catch (e) {
      if (e.code == 'already_fresh') return null;
      rethrow;
    }
  }

  /// Оновити лише погоду збереженого прогнозу — без списання, раз на 3 години (гриби дня
  /// лишаються). `null` — ще рано (`409 already_fresh`).
  Future<AnalysisResult?> weatherRefresh(String areaId, {Map<String, dynamic>? forest}) async {
    try {
      return AnalysisResult.fromJson(await _api.post('/v1-analysis', body: {
        'area_id': areaId,
        'refresh': 'weather',
        if (forest != null) 'forest': forest,
      }) as Map<String, dynamic>);
    } on ApiException catch (e) {
      if (e.code == 'already_fresh') return null;
      rethrow;
    }
  }

  /// Уточнити ліс ділянки вручну й одразу переаналізувати (ADR-015 §15.6).
  /// [override] `null` — «Скинути до карти». Понад 2 на добу — `429 forest_edit_limit_reached`.
  Future<AnalysisResult> refineForest(String areaId, ForestOverride? override, {Map<String, dynamic>? forest}) async =>
      AnalysisResult.fromJson(await _api.put('/v1-analysis/areas/$areaId/forest', body: {
        'override': override?.toJson(),
        if (forest != null) 'forest': forest,
      }) as Map<String, dynamic>);

  /// Підписати ділянку («Біля Броників», до 24 символів); `null` або порожньо — «Ділянка N».
  /// Повертає готову назву клітинки із сервера.
  Future<String> renameArea(String areaId, String? label) async {
    final data = await _api.put('/v1-analysis/areas/$areaId', body: {'label': label}) as Map<String, dynamic>;
    return data['title'] as String? ?? label ?? '';
  }

  Future<void> deleteArea(String areaId) async {
    await _api.delete('/v1-analysis/areas/$areaId');
  }

  /// «Знайшли?»: чи питати після походу [trip] — вирішує сервер (B3.11).
  Future<TripFeedbackPrompt> feedbackPrompt(TripSummary trip) async => TripFeedbackPrompt.fromJson(
        await _api.get('/v1-analysis/feedback', query: {'lat': '${trip.lat}', 'lng': '${trip.lng}', 'day': trip.day})
            as Map<String, dynamic>,
      );

  /// Відповідь «Знайшли? Так / Ні» ([answer]: `found` | `not_found`).
  Future<TripFeedbackResult> sendFeedback(TripSummary trip, String answer) async => TripFeedbackResult.fromJson(
        await _api.post('/v1-analysis/feedback', body: {'lat': trip.lat, 'lng': trip.lng, 'day': trip.day, 'answer': answer})
            as Map<String, dynamic>,
      );
}
