import 'dart:typed_data';

import 'package:crypto/crypto.dart' show sha256;
import 'package:dio/dio.dart';

import '../api/api_client.dart';
import '../api/api_exception.dart';
import '../local/offline_cache.dart';
import '../models/pick.dart';

/// Тук-туки (`/v1-picks`): карта, картка точки, список видів і створення точки.
///
/// Створення — три кроки (ADR-002), фото ніколи не передається як base64:
///   1. `POST /v1-picks/upload-url` → посилання для завантаження;
///   2. `PUT` файлу за посиланням (потоком з диска);
///   3. `POST /v1-picks` → точка.
/// Усі кроки безпечно повторювати з тим самим `client_id`.
class PicksRepository {
  PicksRepository(this._api, {required Dio uploads, OfflineCache? cache})
      : _uploads = uploads,
        _cache = cache;

  final ApiClient _api;

  /// Без інтернету — останні точки від друзів, картки точок і власні точки (PO 2026-12-20).
  final OfflineCache? _cache;

  Future<T> _get<T>(String name, Future<Object?> Function() get, T Function(Object? raw) parse) =>
      _cache == null ? get().then(parse) : _cache.fetch(name, get, parse);

  /// Окремий Dio без `apikey` / `Authorization`: посилання вже містить дозвіл.
  final Dio _uploads;

  /// Точки своєї області: публічні інших людей + власні. [mine] додає власні приватні.
  Future<PicksMap> fetchMap({bool mine = false, int? regionId, int? cacheRegionId}) => _get(
        'picks_map_${mine ? 'mine' : 'public'}${cacheRegionId == null ? '' : '_$cacheRegionId'}',
        () => _api.get('/v1-picks/map', query: {'mine': mine ? 'true' : 'false', 'region_id': ?regionId}),
        (r) => PicksMap.fromJson(r as Map<String, dynamic>),
      );

  Future<PickCard> fetchCard(String id, {int? regionId}) =>
      _get('pick_$id${regionId == null ? '' : '_$regionId'}', () => _api.get('/v1-picks/$id', query: regionId == null ? null : {'region_id':regionId}), (r) => PickCard.fromJson(r as Map<String, dynamic>));

  /// Довідник видів для вибору назви.
  /// Змінити свою точку (B3.4): видимість і/або опис. [clearDescription] прибирає опис.
  /// Ліміти, правила видимості й зсув місця вирішує сервер; відмову повертає як [ApiException].
  /// [aiCheck] — перевірка фото на телефоні, коли точку публікують ([PickCard.photoCheckNeeded]).
  Future<void> updatePick(String id,
      {String? visibility, String? description, bool clearDescription = false, Map<String, dynamic>? aiCheck, List<List<List<double>>>? forestContour}) async {
    await _api.patch('/v1-picks/$id', body: {
      'visibility': ?visibility,
      'ai_check': ?aiCheck,
      'forest_contour': ?forestContour,
      if (clearDescription) 'description': null else 'description': ?description,
    });
  }

  /// Поскаржитися на фото чужої публічної точки. Повертає відповідь сервера словами.
  Future<String?> reportPhoto(String id, String reason, {int? regionId}) async {
    final data = await _api.post('/v1-picks/$id/photo-report${regionId == null ? '' : '?region_id=$regionId'}', body: {'reason': reason}) as Map<String, dynamic>;
    return data['label'] as String?;
  }

  /// Фото своєї точки за тимчасовим посиланням — щоб перевірити його на телефоні.
  Future<Uint8List> fetchPhoto(String url) async {
    try {
      final res = await _uploads.get<List<int>>(url, options: Options(responseType: ResponseType.bytes));
      return Uint8List.fromList(res.data!);
    } on DioException catch (e) {
      throw ApiException(code: ApiException.networkError, statusCode: e.response?.statusCode);
    }
  }

  /// Видалити свою точку (B3.4, soft delete на сервері).
  Future<void> deletePick(String id) async {
    await _api.delete('/v1-picks/$id');
  }

  /// Які з власних точок [ids] видалено — з будь-якого телефона. Помилка — виняток, а не порожній список.
  Future<Set<String>> fetchDeleted(List<String> ids) async {
    final data = await _api.post('/v1-picks/deleted', body: {'ids': ids}) as Map<String, dynamic>;
    return (data['deleted'] as List<dynamic>).cast<String>().map((id) => id.toLowerCase()).toSet();
  }

  /// Поділитися своєю приватною точкою з друзями (B9.4). Повертає підпис «Бачать N друзів».
  /// Правила (лише друзі, лише приватна, до 20) перевіряє сервер.
  Future<String?> sharePick(String id, List<String> friendIds) async {
    final data = await _api.post('/v1-picks/$id/shares', body: {'friend_ids': friendIds}) as Map<String, dynamic>;
    return data['label'] as String?;
  }

  /// Відкликати доступ: в одного друга ([friendId]) або в усіх (`null`).
  Future<void> revokeShare(String id, {String? friendId}) async {
    await _api.delete(friendId == null ? '/v1-picks/$id/shares' : '/v1-picks/$id/shares/$friendId');
  }

  /// Точки, якими з вами поділилися друзі.
  Future<List<SharedPick>> fetchShared() => _get('shared_picks', () => _api.get('/v1-picks/shared'), (r) {
        final data = r as Map<String, dynamic>;
        return [
          for (final e in ((data['picks'] as List<dynamic>?) ?? const []).cast<Map<String, dynamic>>()) SharedPick.fromJson(e),
        ];
      });

  /// Без інтернету — останній список, щоб назвати знахідку в лісі.
  Future<SpeciesList> fetchSpecies() =>
      _get('pick_species', () => _api.get('/v1-picks/species'), (r) => SpeciesList.fromJson(r as Map<String, dynamic>));

  /// Межа розміру фото — як у bucket `mushroom-photos` на сервері.
  static const int maxPhotoBytes = 5 * 1024 * 1024;
  static const Set<String> photoTypes = {'image/jpeg', 'image/png', 'image/webp'};

  /// Used by the form while it prepares the file and optional AI metadata.
  void Function() captureSessionGuard() => _api.captureSessionGuard();

  Future<CreatedPick> createPick(NewPick pick, PickPhoto photo) async {
    // Захист від некоректного виклику: без фото або з неприйнятним фото точку не створюємо.
    if (photo.sizeBytes <= 0 || photo.sizeBytes > maxPhotoBytes || !photoTypes.contains(photo.contentType)) {
      throw const ApiException(code: ApiException.invalidPhoto);
    }
    final requireSession = captureSessionGuard();
    // Саме той файл, що піде на сервер: за ним сервер відрізнить повтор від іншого знімка.
    final sha = (await sha256.bind(photo.openRead()).first).toString();
    requireSession();
    final target = await _api.post('/v1-picks/upload-url', body: {
      'client_id': pick.clientId,
      'content_type': photo.contentType,
      'size_bytes': photo.sizeBytes,
    }) as Map<String, dynamic>;
    final uploadUrl = target['upload_url'];
    final path = target['path'];
    if (uploadUrl is! String || path is! String) {
      throw const ApiException(code: ApiException.invalidResponse);
    }

    requireSession();
    try {
      await _upload(uploadUrl, photo);
    } on ApiException {
      requireSession();
      rethrow;
    }
    // The signed PUT may finish after logout, but finalizing the find must
    // not send the old photo path under a different account.
    requireSession();

    final description = pick.description?.trim();
    final created = await _api.post('/v1-picks', body: {
      'client_id': pick.clientId,
      'path': path,
      'photo_sha256': sha,
      'lat': pick.point.latitude,
      'lng': pick.point.longitude,
      'captured_at': pick.capturedAt.toUtc().toIso8601String(),
      'visibility': pick.visibility.wire,
      'species_id': pick.speciesId,
      if (description != null && description.isNotEmpty) 'description': description,
      if (pick.aiCheck != null) 'ai_check': pick.aiCheck,
      if (pick.replyTo != null) 'reply_to': pick.replyTo,
      if (pick.locationMocked != null) 'location_mocked': pick.locationMocked,
      if (pick.retainLocalPhoto) 'retain_local_photo': true,
      'forest_contour': ?pick.forestContour,
    });
    return CreatedPick.fromJson(created as Map<String, dynamic>);
  }

  Future<void> _upload(String uploadUrl, PickPhoto photo) async {
    final Response<dynamic> res;
    try {
      res = await _uploads.put<dynamic>(
        uploadUrl,
        data: photo.openRead(),
        options: Options(
          headers: {
            Headers.contentTypeHeader: photo.contentType,
            Headers.contentLengthHeader: photo.sizeBytes,
          },
          validateStatus: (_) => true,
        ),
      );
    } on DioException catch (e) {
      throw ApiException(code: ApiException.networkError, statusCode: e.response?.statusCode);
    }
    final status = res.statusCode ?? 0;
    if (status < 200 || status >= 300) {
      throw ApiException(code: ApiException.uploadFailed, statusCode: status);
    }
  }
}
