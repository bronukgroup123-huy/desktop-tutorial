import 'dart:async';
import '../api/api_client.dart';
import '../api/api_exception.dart';
import '../local/local_store.dart';
import '../models/region.dart';
import 'package:flutter_client/core/app_clock.dart';

enum GeometryDetail { low, medium, high }

/// Довідник областей і їхні кордони.
class RegionsRepository {
  RegionsRepository(this._api, this._store, {DateTime Function()? now}) : _now = now ?? clock.now;

  final ApiClient _api;
  final LocalStore _store;
  final DateTime Function() _now;
  final Map<String, RegionGeometry> _memory = {};

  /// Кордони змінюються вкрай рідко — перевіряємо раз на тиждень.
  static const Duration refreshAfter = Duration(days: 7);

  /// Список областей для онбордингу (`GET /regions`, публічний; потрібен інтернет).
  Future<List<RegionSummary>> fetchRegions() async {
    final data = await _api.get('/regions') as List<dynamic>;
    return data
        .map((e) => RegionSummary.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);
  }

  /// Кеш залишається на сервері: кожне відкриття перевіряє чинний Pro.
  Future<UkraineOverview> fetchUkraineOverview() async => UkraineOverview.fromJson(
    await _api.get('/v1-regions/geometry',query:{'all':'true','level':'low'}) as Map<String,dynamic>);

  /// Кордон області (`GET /v1-regions/{slug}/geometry`): пам'ять → телефон → мережа.
  /// Без інтернету — збережена копія.
  Future<RegionGeometry> fetchGeometry(
    String slug, {
    GeometryDetail detail = GeometryDetail.medium,
    Set<String> retainSlugs = const {},
  }) async {
    final key = 'geometry_${slug}_${detail.name}';
    final inMemory = _memory[key];
    if (inMemory != null) return inMemory;

    final cached = await _store.read(key);
    if (cached != null) {
      // Кордон області майже не змінюється: збережена копія показується одразу, а
      // застаріла (> доби) оновлюється у фоні — карта не чекає на слабкий інтернет.
      if (_now().difference(cached.savedAt) >= refreshAfter) unawaited(_refreshGeometry(slug, detail, key, retainSlugs));
      return _memory[key] = RegionGeometry.fromJson(cached.data as Map<String, dynamic>);
    }
    return _downloadGeometry(slug, detail, key, retainSlugs);
  }

  Future<void> _refreshGeometry(String slug, GeometryDetail detail, String key, Set<String> retainSlugs) async {
    try {
      await _downloadGeometry(slug, detail, key, retainSlugs);
    } catch (_) {
      // немає мережі — лишається збережена копія, спробуємо наступного разу
    }
  }

  Future<RegionGeometry> _downloadGeometry(String slug, GeometryDetail detail, String key, Set<String> retainSlugs) async {
    final cached = await _store.read(key);
    try {
      final data = await _api.get(
        '/v1-regions/${Uri.encodeComponent(slug)}/geometry',
        query: {'detail': detail.name},
      );
      // дата копії — з того самого годинника, що й перевірка «застаріла» (інакше тести й зсув часу ламаються)
      await _store.write(key, data, savedAt: _now());
      await _store.deleteByPrefixRetaining('geometry_', except: key, keepPrefixes: retainSlugs.map((s) => 'geometry_${s}_').toSet());
      return _memory[key] = RegionGeometry.fromJson(data as Map<String, dynamic>);
    } on ApiException catch (e) {
      if (e.isNetworkError && cached != null) {
        return _memory[key] = RegionGeometry.fromJson(cached.data as Map<String, dynamic>);
      }
      rethrow;
    }
  }
}
