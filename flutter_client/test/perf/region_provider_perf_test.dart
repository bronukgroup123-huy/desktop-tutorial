import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_client/data/models/geo.dart';
import 'package:flutter_client/data/models/me.dart';
import 'package:flutter_client/data/models/region.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/data/repositories/forest_zones_repository.dart';
import 'package:flutter_client/data/repositories/regions_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import '../data/models_test.dart' show meJson;

class _Me extends MeNotifier {
  _Me(this.initial);
  final Me initial;

  @override
  Future<Me?> build() async => initial;
}

class _Regions implements RegionsRepository {
  final calls = <(String, Set<String>)>[];
  bool offline = false;
  Completer<void>? gate;

  @override
  Future<RegionGeometry> fetchGeometry(
    String slug, {
    GeometryDetail detail = GeometryDetail.medium,
    Set<String> retainSlugs = const {},
  }) async {
    calls.add((slug, retainSlugs));
    await gate?.future;
    if (offline) throw StateError('no network');
    return RegionGeometry(
      id: slug == 'kyivska' ? 1 : 2,
      slug: slug,
      name: slug,
      bounds: GeoBounds(
        southWest: const LatLng(49, 29),
        northEast: const LatLng(50, 30),
      ),
      center: const LatLng(49.5, 29.5),
      zoom: 7,
      polygons: const [],
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Forests implements ForestZonesRepository {
  final calls = <(String, int?, Set<String>)>[];
  bool offline = false;
  Completer<void>? gate;

  @override
  Stream<ForestLoad> loadRegion(
    String slug,
    GeoBounds regionBounds, {
    RegionForestFiles? files,
    bool forceRefresh = false,
    int? regionId,
    Set<String> retainSlugs = const {},
  }) async* {
    calls.add((slug, regionId, retainSlugs));
    await gate?.future;
    yield ForestLoad(
      zones: const [],
      done: 1,
      total: 1,
      failed: offline ? 1 : 0,
      offline: offline,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Map<String, dynamic> profile({
  String id = 'a',
  bool active = false,
  String? extra,
  int rating = 0,
}) => {
  ...meJson(region: {'id': 1, 'slug': 'kyivska', 'name': 'Київська'}),
  'id': id,
  'is_guest': false,
  'is_pro': active,
  'extra_region_active': active,
  if (extra != null) 'extra_region': {'id': 2, 'slug': extra, 'name': extra},
  'rating': rating,
};

void main() {
  test(
    'three profile refreshes do not reload region geometry, forests or selected map region',
    () async {
      final me = _Me(Me.fromJson(profile()));
      final regions = _Regions();
      final forests = _Forests();
      final c = ProviderContainer(
        overrides: [
          meProvider.overrideWith(() => me),
          regionsRepositoryProvider.overrideWithValue(regions),
          forestZonesRepositoryProvider.overrideWithValue(forests),
        ],
      );
      addTearDown(c.dispose);
      await c.read(meProvider.future);
      final geoSub = c.listen(regionGeometryProvider('kyivska'), (_, _) {});
      final forestSub = c.listen(regionForestsProvider('kyivska'), (_, _) {});
      var mapChanges = 0;
      final mapSub = c.listen(mapRegionProvider, (_, _) => mapChanges++);
      addTearDown(geoSub.close);
      addTearDown(forestSub.close);
      addTearDown(mapSub.close);
      await c.read(regionGeometryProvider('kyivska').future);
      await c.read(regionForestsProvider('kyivska').future);
      for (var i = 0; i < 3; i++) {
        // New Me and HomeRegion objects on every server response.
        me.replace(Me.fromJson(profile(rating: i + 1)));
        await c.pump();
        await c.read(regionGeometryProvider('kyivska').future);
        await c.read(regionForestsProvider('kyivska').future);
      }
      debugPrint(
        'PERF region geometry=${regions.calls.length}, forests=${forests.calls.length}, map changes=$mapChanges',
      );
      expect(
        [regions.calls.length, forests.calls.length, mapChanges],
        [1, 1, 0],
      );
    },
  );

  test(
    'extra-region grants, expiry and account change invalidate the relevant scope',
    () async {
      final me = _Me(Me.fromJson(profile()));
      final regions = _Regions();
      final forests = _Forests();
      final c = ProviderContainer(
        overrides: [
          meProvider.overrideWith(() => me),
          regionsRepositoryProvider.overrideWithValue(regions),
          forestZonesRepositoryProvider.overrideWithValue(forests),
        ],
      );
      addTearDown(c.dispose);
      await c.read(meProvider.future);
      final p = regionForestsProvider('kyivska');
      final sub = c.listen(p, (_, _) {});
      addTearDown(sub.close);
      await c.read(p.future);
      me.replace(Me.fromJson(profile(active: true, extra: 'lvivska')));
      await c.pump();
      await c.read(p.future);
      expect(forests.calls.last.$3, {'kyivska', 'lvivska'});
      c.read(selectedMapRegionProvider('a').notifier).state = 'lvivska';
      expect(c.read(mapRegionProvider)?.slug, 'lvivska');
      final extra = regionForestsProvider('lvivska');
      final extraSub = c.listen(extra, (_, _) {});
      addTearDown(extraSub.close);
      await c.read(extra.future);
      expect(forests.calls.last.$2, 2);
      var n = forests.calls.where((x) => x.$1 == 'lvivska').length;
      me.replace(Me.fromJson(profile(extra: 'lvivska')));
      await c.pump();
      expect(c.read(mapRegionProvider)?.slug, 'kyivska');
      await c.read(p.future);
      expect((await c.read(extra.future)).done, 0);
      expect(forests.calls.where((x) => x.$1 == 'lvivska').length, n);
      // Switching to another account with the same home region still refreshes its scope.
      n = regions.calls.where((x) => x.$1 == 'kyivska').length;
      me.replace(Me.fromJson(profile(id: 'b')));
      await c.pump();
      await c.read(p.future);
      expect(regions.calls.where((x) => x.$1 == 'kyivska').length, n + 1);
      expect(forests.calls.last.$3, {'kyivska'});
      expect(c.read(mapRegionProvider)?.slug, 'kyivska');
    },
  );

  test('без інтернету: кордон і ліси самі повторюються зі свіжим профілем, далі — ні', () async {
    final me = _Me(Me.fromJson(profile()));
    final regions = _Regions()..offline = true;
    final forests = _Forests()..offline = true;
    final c = ProviderContainer(
      overrides: [
        meProvider.overrideWith(() => me),
        regionsRepositoryProvider.overrideWithValue(regions),
        forestZonesRepositoryProvider.overrideWithValue(forests),
      ],
    );
    addTearDown(c.dispose);
    await c.read(meProvider.future);
    final p = regionForestsProvider('kyivska');
    final sub = c.listen(p, (_, _) {}, onError: (_, _) {});
    addTearDown(sub.close);
    Future<void> refresh(int rating) async {
      me.replace(Me.fromJson(profile(rating: rating)));
      for (var i = 0; i < 5; i++) {
        await c.pump();
        await Future<void>.delayed(Duration.zero);
      }
    }

    await refresh(1);
    expect(sub.read().hasError, isTrue);
    regions.offline = false;
    await refresh(2);
    expect(sub.read().valueOrNull?.failed, 1, reason: 'кордон уже є, ліси ще без інтернету');
    forests.offline = false;
    await refresh(3);
    expect(sub.read().valueOrNull?.failed, 0);
    final n = (regions.calls.length, forests.calls.length);
    await refresh(4);
    await refresh(5);
    expect((regions.calls.length, forests.calls.length), n, reason: 'усе завантажено — профіль більше нічого не перезапускає');
  });

  test('свіжий профіль прийшов посеред завантаження: невдале повторюємо один раз, вдале — ні', () async {
    for (final fails in [true, false]) {
      final me = _Me(Me.fromJson(profile()));
      final regions = _Regions();
      final forests = _Forests();
      final c = ProviderContainer(
        overrides: [
          meProvider.overrideWith(() => me),
          regionsRepositoryProvider.overrideWithValue(regions),
          forestZonesRepositoryProvider.overrideWithValue(forests),
        ],
      );
      await c.read(meProvider.future);
      Future<void> settle() async {
        for (var i = 0; i < 6; i++) {
          await c.pump();
          await Future<void>.delayed(Duration.zero);
        }
      }

      // Кордон завантажується; профіль приходить раніше, ніж воно скінчилось.
      final gate = regions.gate = Completer();
      regions.offline = fails;
      final p = regionForestsProvider('kyivska');
      final sub = c.listen(p, (_, _) {}, onError: (_, _) {});
      await settle();
      me.replace(Me.fromJson(profile(rating: 1)));
      await settle();
      expect(regions.calls, hasLength(1), reason: 'завантаження, що триває, не обриваємо');
      gate.complete();
      await settle();
      expect(regions.calls, hasLength(fails ? 2 : 1));

      // Те саме з лісами.
      regions
        ..gate = null
        ..offline = false;
      me.replace(Me.fromJson(profile(rating: 2)));
      await settle();
      final before = forests.calls.length;
      final wait = forests.gate = Completer();
      forests.offline = fails;
      c.invalidate(p);
      await settle();
      me.replace(Me.fromJson(profile(rating: 3)));
      await settle();
      wait.complete();
      await settle();
      expect(forests.calls, hasLength(before + (fails ? 2 : 1)));
      sub.close();
      c.dispose();
    }
  });
}
