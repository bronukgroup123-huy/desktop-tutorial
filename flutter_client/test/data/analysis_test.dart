import 'dart:math' as math;
import 'dart:io';

import 'package:flutter/painting.dart';
import 'package:flutter_client/data/local/local_store.dart';
import 'package:flutter_client/data/api/api_exception.dart';
import 'package:flutter_client/data/models/analysis.dart';
import 'package:flutter_client/data/models/geo.dart';
import 'package:flutter_client/data/repositories/analysis_repository.dart';
import 'package:flutter_client/data/models/forest_zone.dart';
import 'package:flutter_client/features/analysis/analysis_square.dart';
import 'package:flutter_client/features/analysis/forest_area.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'fake_adapter.dart';

Map<String, dynamic> overviewJson() => {
      'sizes': [
        {'size_km': 5, 'label': '5×5 км', 'available': true, 'lock_label': null},
        {'size_km': 10, 'label': '10×10 км', 'available': false, 'lock_label': 'Доступно в Pro'},
      ],
      'areas': [
        {'id': 'area-1', 'slot': 1, 'lat': 50.4, 'lng': 30.5, 'size_km': 5, 'size_label': '5×5 км'},
      ],
      'usage': {'used': 2, 'limit': 5, 'label': 'Сьогодні: 2 з 5 аналізів'},
      'hint_label': 'Торкніться карти, щоб обрати центр ділянки',
    };

Map<String, dynamic> resultJson() => {
      'area': {
        'id': 'area-1',
        'slot': 1,
        'lat': 50.4501,
        'lng': 30.5234,
        'size_km': 5,
        'size_label': '5×5 км',
        'bbox': [30.488, 50.4276, 30.5588, 50.4726],
      },
      'date': '2026-11-11',
      'forest': {
        'summary_label': 'Ліс займає ≈ 9,4 км² з 25 км² ділянки',
        'types': [
          {
            'forest_type': 'pine',
            'type_label': 'Сосновий ліс',
            'type_color': '#81c784',
            'area_label': '≈ 8,4 км²',
            'age_label': '~60 р.',
          },
          {
            'forest_type': 'oak',
            'type_label': 'Дубовий ліс',
            'type_color': '#4caf50',
            'area_label': '≈ 1,0 км²',
            'age_label': null,
          },
        ],
      },
      'top1': {
        'mushroom_type': 'boletus_edulis',
        'name_ua': 'Білий гриб',
        'level': 'high',
        'level_label': 'Висока ймовірність',
        'level_color': '#22c55e',
        'when_label': 'Зараз — 3 дні після дощу',
        'where_label': 'Південні схили',
        'why_labels': ['Дощ 16 мм за останні 3 дні'],
        'forest_label': 'Сосновий ліс',
      },
      'alternative': null,
      'weather': {
        'icon': 'rain',
        'temp_label': '5°…12°, у середньому 9° за тиждень',
        'humidity_label': 'Вологість 82%',
        'rain_label': 'Опади: 6 мм за 3 дні, 14 мм за тиждень',
      },
      'warnings': ['Не збирайте гриби біля доріг.'],
      'usage': {'used': 3, 'limit': 5, 'label': 'Сьогодні: 3 з 5 аналізів'},
    };

void main() {
  test('AnalysisOverview: розміри з замком Pro, збережена ділянка, ліміт', () {
    final o = AnalysisOverview.fromJson(overviewJson());
    expect(o.sizes.map((s) => s.sizeKm), [5, 10]);
    expect(o.sizes.first.available, isTrue);
    expect(o.sizes.last.available, isFalse);
    expect(o.sizes.last.lockLabel, 'Доступно в Pro');
    expect(o.areas.single.center, const LatLng(50.4, 30.5));
    expect(o.areas.single.bounds, isNull);
    expect(o.usage.label, 'Сьогодні: 2 з 5 аналізів');
    expect(o.hintLabel, isNotEmpty);
  });

  test('AnalysisResult: ліс, види з рівнями, базова погода, межі ділянки', () {
    final r = AnalysisResult.fromJson(resultJson());
    expect(r.area.sizeLabel, '5×5 км');
    expect(r.area.bounds!.southWest, const LatLng(50.4276, 30.488));
    expect(r.area.bounds!.northEast, const LatLng(50.4726, 30.5588));
    expect(r.forestSummaryLabel, startsWith('Ліс займає'));
    expect(r.forestTypes.first.typeLabel, 'Сосновий ліс');
    expect(r.forestTypes.first.typeColor, const Color(0xFF81C784));
    expect(r.forestTypes.first.ageLabel, '~60 р.');
    expect(r.forestTypes.last.ageLabel, isNull);
    expect(r.top1!.species.levelLabel, 'Висока ймовірність');
    expect(r.top1!.forestLabel, 'Сосновий ліс');
    expect(r.alternative, isNull);
    expect(r.weather!.rainLabel, startsWith('Опади'));
    expect(r.warnings.single, contains('доріг'));
    expect(r.usage.used, 3);
    expect(r.noDataReason, isNull);
  });

  test('AnalysisResult: немає кандидатів і погоди', () {
    final json = resultJson();
    json['top1'] = null;
    json['weather'] = null;
    json['no_data_reason'] = 'out_of_season';
    final r = AnalysisResult.fromJson(json);
    expect(r.top1, isNull);
    expect(r.weather, isNull);
    expect(r.noDataReason, 'out_of_season');
  });

  test('AnalysisRepository: GET /v1-analysis і POST з центром та розміром', () async {
    final (api, adapter) = makeClient(
      (req) => FakeResponse(200, {'data': req.method == 'GET' ? overviewJson() : resultJson()}),
    );
    final repo = AnalysisRepository(api);

    expect((await repo.fetchOverview()).sizes.length, 2);
    expect(adapter.requests[0].path, '/v1-analysis');

    final result = await repo.createArea(center: const LatLng(50.4501, 30.5234), sizeKm: 5);
    expect(adapter.requests[1].method, 'POST');
    expect(adapter.requests[1].data, {'lat': 50.4501, 'lng': 30.5234, 'size_km': 5});
    expect(result.top1!.species.nameUa, 'Білий гриб');

    // Ліс із карти застосунку йде в тіло запиту.
    await repo.createArea(
      center: const LatLng(50.4501, 30.5234),
      sizeKm: 5,
      forest: {'forest_km2': 3.2, 'types': []},
    );
    expect((adapter.requests[2].data as Map)['forest'], {'forest_km2': 3.2, 'types': []});
  });

  test('Comparison preserves server ranking and request id', () async {
    final (api, adapter) = makeClient((req) => FakeResponse(200, {'data': {
      'date': '2026-11-11', 'summary_label': 'Серверний прогноз',
      'ranking': [
        {'area_id': 'b', 'title': 'Ділянка Б', 'rank': 1, 'level_label': 'Висока', 'species_label': 'Білий гриб'},
        {'area_id': 'a', 'title': 'Ділянка А', 'rank': 2, 'level_label': 'Низька', 'species_label': null},
      ],
    }}));
    final repo = AnalysisRepository(api);
    final comparison = await repo.compareAreas(['a', 'b'], '2026-11-11', 'request-id');
    expect(comparison.ranking.map((r) => r.areaId), ['b', 'a']);
    expect(comparison.summaryLabel, 'Серверний прогноз');
    expect(adapter.requests.single.path, '/v1-analysis/compare');
    expect(adapter.requests.single.data, {'area_ids': ['a', 'b'], 'date': '2026-11-11', 'request_id': 'request-id'});
    expect(AnalysisOverview.fromJson(overviewJson()).compareDates, isEmpty);
    expect(AnalysisOverview.fromJson({...overviewJson(), 'compare_dates': ['2026-11-11']}).compareDates, ['2026-11-11']);
  });

  test('AnalysisRepository: повторний аналіз за area_id і видалення ділянки', () async {
    final (api, adapter) = makeClient(
      (req) => FakeResponse(200, {
        'data': req.method == 'DELETE' ? {'deleted': true} : resultJson()
      }),
    );
    final repo = AnalysisRepository(api);
    await repo.analyzeArea('area-1', forest: {'forest_km2': 1.5, 'types': []});
    expect(adapter.requests[0].data, {
      'area_id': 'area-1',
      'forest': {'forest_km2': 1.5, 'types': []}
    });
    await repo.deleteArea('area-1');
    expect([adapter.requests[1].method, adapter.requests[1].path], ['DELETE', '/v1-analysis/areas/area-1']);
  });

  test('AnalysisOverview: ділянки з лімітом і останнім результатом; можна створити нову чи ні', () {
    final json = overviewJson();
    json['areas'] = <dynamic>[
      <String, dynamic>{
        ...(json['areas'] as List)[0] as Map<String, dynamic>,
        'usage': {'used': 2, 'limit': 5, 'label': 'Сьогодні: 2 з 5 аналізів'},
        'last_result': resultJson(),
        'last_analyzed_at': '2026-11-12T08:00:00Z',
      },
    ];
    json['can_create'] = false;
    json['create_hint_label'] = 'Видаліть стару';
    final o = AnalysisOverview.fromJson(json);
    final a = o.areas.single;
    expect([a.title, a.usage!.used, a.lastResult!.top1!.species.nameUa], ['Ділянка 1', 2, 'Білий гриб']);
    expect([o.canCreate, o.createHintLabel], [false, 'Видаліть стару']);
    expect(o.areaById('area-1'), same(a));
    // без `slots` у відповіді (старий офлайн-знімок) — клітинки з ділянок: решта під замком
    expect(o.slots.map((s) => '${s.state.name}:${s.title}'), ['area:Ділянка 1', 'locked:Ділянка 2', 'locked:Ділянка 3']);
    expect(o.labelMax, 24);
  });

  test('Назва ділянки: власна назва з сервера, клітинки, перейменування', () async {
    final json = overviewJson();
    json['areas'] = <dynamic>[
      {...(json['areas'] as List)[0] as Map<String, dynamic>, 'label': 'Біля Броників', 'title': 'Біля Броників'},
    ];
    json['slots'] = [
      {'slot': 1, 'state': 'area', 'area_id': 'area-1', 'title': 'Біля Броників', 'subtitle': '5×5 км'},
      {'slot': 2, 'state': 'empty', 'area_id': null, 'title': 'Нова ділянка', 'subtitle': null},
      {'slot': 3, 'state': 'locked', 'area_id': null, 'title': 'Ділянка 3', 'locked_label': 'Ще 2 ділянки — у Pro'},
    ];
    json['label_max'] = 24;
    final o = AnalysisOverview.fromJson(json);
    expect([o.areas.single.label, o.areas.single.title], ['Біля Броників', 'Біля Броників']);
    expect(o.slots.map((s) => s.state), [AnalysisSlotState.area, AnalysisSlotState.empty, AnalysisSlotState.locked]);
    expect([o.slots[0].areaId, o.slots[0].subtitle, o.slots[2].lockedLabel], ['area-1', '5×5 км', 'Ще 2 ділянки — у Pro']);

    final (api, adapter) = makeClient((req) => FakeResponse(200, {
          'data': {'id': 'area-1', 'label': null, 'title': 'Ділянка 1'},
        }));
    expect(await AnalysisRepository(api).renameArea('area-1', null), 'Ділянка 1');
    expect([adapter.requests.single.method, adapter.requests.single.path, adapter.requests.single.data],
        ['PUT', '/v1-analysis/areas/area-1', {'label': null}]);
  });

  test('AnalysisRepository: без інтернету — збережені ділянки з часом збереження', () async {
    final dir = Directory.systemTemp.createTempSync('mr_analysis_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = LocalStore(dir);
    var online = true;
    final (api, _) = makeClient(
      (_) => online ? FakeResponse(200, {'data': overviewJson()}) : const FakeResponse.offline(),
    );
    final repo = AnalysisRepository(api, store);
    expect((await repo.fetchOverview(userId: 'u1')).offlineSince, isNull);
    online = false;
    final cached = await repo.fetchOverview(userId: 'u1');
    expect([cached.areas.length, cached.offlineSince != null], [1, true]);
    // кеш іншого користувача не підставляється
    await expectLater(repo.fetchOverview(userId: 'u2'), throwsA(isA<ApiException>()));
  });

  test('AnalysisRepository: 10×10 без Pro → текст із сервера', () async {
    final (api, _) = makeClient((_) => const FakeResponse(403, {
          'error': 'pro_required',
          'message': 'Ділянка 10×10 км доступна в Pro. Безкоштовно — ділянка 5×5 км.',
        }));
    await expectLater(
      AnalysisRepository(api).createArea(center: const LatLng(50.45, 30.52), sizeKm: 10),
      throwsA(isA<ApiException>()
          .having((e) => e.code, 'code', 'pro_required')
          .having((e) => e.userMessage, 'userMessage', contains('Pro'))),
    );
  });

  test('Уточнення лісу: поля з сервера, тіло PUT, «скинути до карти» — override: null', () async {
    final json = resultJson();
    final forest = json['forest'] as Map<String, dynamic>;
    final types = forest['types'] = <dynamic>[...forest['types'] as List];
    types[0] = <String, dynamic>{
      ...types[0] as Map,
      'species': ['pine', 'spruce'],
      'species_label': 'сосна, ялина · уточнено вами',
    };
    forest
      ..['extra'] = [
        {'species': 'oak', 'label': 'Дуб', 'presence': 'present', 'presence_label': 'є місцями · уточнено вами'},
      ]
      ..['refined'] = true
      ..['refine_note_label'] = 'Уточнення діє лише для вашої ділянки.';
    final r = AnalysisResult.fromJson(json);
    expect(r.forestTypes.first.forestType, 'pine');
    expect(r.forestTypes.first.species, ['pine', 'spruce']);
    expect(r.forestTypes.first.speciesLabel, 'сосна, ялина · уточнено вами');
    expect(r.forestTypes[1].speciesLabel, isNull);
    expect([r.forestExtra.single.label, r.forestExtra.single.presenceLabel], ['Дуб', 'є місцями · уточнено вами']);
    expect([r.forestRefined, r.refineNoteLabel], [true, 'Уточнення діє лише для вашої ділянки.']);
    // старий результат без нових полів — розбирається
    expect(AnalysisResult.fromJson(resultJson()).forestRefined, isFalse);

    final ov = overviewJson()
      ..['forest_edit_options'] = {
        'species': [
          {'code': 'pine', 'label': 'Сосна'},
          {'code': 'oak', 'label': 'Дуб'},
        ],
        'presence': [
          {'code': 'dominant', 'label': 'переважає'},
          {'code': 'present', 'label': 'є місцями'},
        ],
      };
    final areas = ov['areas'] = <dynamic>[...ov['areas'] as List];
    areas[0] = <String, dynamic>{...areas[0] as Map}
      ..['forest_override'] = {
        'types': [
          {'forest_type': 'coniferous', 'species': ['pine']},
        ],
        'extra': [],
      }
      ..['forest_edit'] = {'used': 1, 'limit': 2, 'can_edit': true, 'label': 'Уточнити ліс сьогодні можна ще 1 раз'};
    final o = AnalysisOverview.fromJson(ov);
    expect(o.forestEditOptions!.species.map((s) => s.label), ['Сосна', 'Дуб']);
    expect(o.areas.single.forestOverride!.types, {
      'coniferous': ['pine'],
    });
    expect([o.areas.single.forestEdit!.canEdit, o.areas.single.forestEdit!.label], [true, 'Уточнити ліс сьогодні можна ще 1 раз']);

    final (api, adapter) = makeClient((req) => FakeResponse(200, {'data': resultJson()}));
    final repo = AnalysisRepository(api);
    await repo.refineForest(
      'area-1',
      const ForestOverride(types: {
        'coniferous': ['pine', 'spruce'],
        'mixed': [],
      }, extra: {
        'oak': 'present',
      }),
      forest: {'forest_km2': 18, 'types': []},
    );
    expect([adapter.requests[0].method, adapter.requests[0].path], ['PUT', '/v1-analysis/areas/area-1/forest']);
    expect(adapter.requests[0].data, {
      'override': {
        'types': [
          {
            'forest_type': 'coniferous',
            'species': ['pine', 'spruce'],
          },
        ],
        'extra': [
          {'species': 'oak', 'presence': 'present'},
        ],
      },
      'forest': {'forest_km2': 18, 'types': []},
    });
    await repo.refineForest('area-1', null);
    expect(adapter.requests[1].data, {'override': null});
  });

  test('squareAround: квадрат потрібного розміру з центром у точці', () {
    const center = LatLng(50.45, 30.52);
    const distance = Distance();
    for (final km in [5, 10]) {
      final sq = squareAround(center, km);
      expect(sq.length, 4);
      final width = distance.as(LengthUnit.Meter, sq[0], sq[1]);
      final height = distance.as(LengthUnit.Meter, sq[1], sq[2]);
      expect(width, closeTo(km * 1000, km * 15));
      expect(height, closeTo(km * 1000, km * 15));
      expect((sq[0].latitude + sq[2].latitude) / 2, closeTo(center.latitude, 1e-9));
      expect((sq[0].longitude + sq[2].longitude) / 2, closeTo(center.longitude, 1e-9));
    }
  });

  test('squareFromBounds: кути за межами із сервера', () {
    final sq = squareFromBounds(GeoBounds.fromBbox(const [30.488, 50.4276, 30.5588, 50.4726]));
    expect(sq, const [
      LatLng(50.4276, 30.488),
      LatLng(50.4276, 30.5588),
      LatLng(50.4726, 30.5588),
      LatLng(50.4726, 30.488),
    ]);
  });

  group('forestContourAround — контур лісу навколо публічної точки (ADR-019 §19.1)', () {
    const at = LatLng(50, 28);
    final perLng = 111.32 * math.cos(50 * math.pi / 180);
    LatLng p(double x, double y) => LatLng(50 + y / 111.32, 28 + x / perLng); // км від точки
    List<LatLng> rect(double x0, double y0, double x1, double y1) => [p(x0, y0), p(x1, y0), p(x1, y1), p(x0, y1)];
    ForestZone zone(List<LatLng> outer, [List<List<LatLng>> holes = const []]) => ForestZone(
        id: 'z', forestType: null, standAgeYears: null, typeLabel: '', typeColor: const Color(0xFF000000),
        polygons: [GeoPolygon(outer: outer, holes: holes)]);
    List<double> span(List<List<double>> ring, int axis) {
      final v = ring.map((q) => axis == 0 ? (q[0] - 28) * perLng : (q[1] - 50) * 111.32);
      return [v.reduce(math.min), v.reduce(math.max)];
    }

    test('великий ліс — лише квадрат ±600 м; галявина йде другим кільцем', () {
      final c = forestContourAround([zone(rect(-20, -20, 20, 20), [rect(0.1, 0.1, 0.3, 0.2), rect(5, 5, 6, 6)])], at)!;
      expect(c, hasLength(2)); // далека галявина не йде
      expect(span(c.first, 0), [closeTo(-0.6, 0.001), closeTo(0.6, 0.001)]);
      expect(span(c.first, 1), [closeTo(-0.6, 0.001), closeTo(0.6, 0.001)]);
      expect(span(c[1], 0), [closeTo(0.1, 0.001), closeTo(0.3, 0.001)]);
    });

    test('поза лісом і посеред галявини — null; за 20 м від краю — ще ліс; з двох контурів — більший', () {
      expect(forestContourAround(const [], at), isNull);
      expect(forestContourAround([zone(rect(0.05, -1, 2, 1))], at), isNull);
      expect(forestContourAround([zone(rect(-1, -1, 1, 1), [rect(-0.1, -0.1, 0.1, 0.1)])], at), isNull);
      expect(forestContourAround([zone(rect(0.02, -1, 2, 1))], at), isNotNull);
      final c = forestContourAround([zone(rect(-0.05, -0.05, 0.05, 0.05)), zone(rect(-0.3, -0.3, 0.3, 0.3))], at)!;
      expect(span(c.first, 0).last, closeTo(0.3, 0.001));
      // надто детальний контур не надсилаємо
      final fine = [for (var i = 0; i < 5000; i++) p(0.4 * math.cos(i * math.pi / 2500), 0.4 * math.sin(i * math.pi / 2500))];
      expect(forestContourAround([zone(fine)], at), isNull);
    });
  });

  group('forestInSquare — ліс у ділянці з полігонів карти', () {
    const center = LatLng(50.45, 30.52);
    final square = squareAround(center, 5); // 25 км²
    double lat(double km) => km / 111.32;
    double lng(double km) => km / (111.32 * 0.6374); // cos(50.45°)

    ForestZone zone(String id, String? type, List<LatLng> outer, {List<List<LatLng>> holes = const []}) => ForestZone(
          id: id,
          forestType: type,
          standAgeYears: null,
          typeLabel: 'ліс',
          typeColor: const Color(0xFF81C784),
          polygons: [GeoPolygon(outer: outer, holes: holes)],
        );

    List<LatLng> rect(double dxKm, double dyKm, double wKm, double hKm) {
      final sw = LatLng(center.latitude + lat(dyKm), center.longitude + lng(dxKm));
      return [
        sw,
        LatLng(sw.latitude, sw.longitude + lng(wKm)),
        LatLng(sw.latitude + lat(hKm), sw.longitude + lng(wKm)),
        LatLng(sw.latitude + lat(hKm), sw.longitude),
      ];
    }

    test('ліс повністю всередині: площа 2×2 = 4 км²', () {
      final r = forestInSquare([zone('a', 'pine', rect(-1, -1, 2, 2))], square);
      expect(r.forestKm2, closeTo(4, 0.05));
      expect(r.byType['pine'], closeTo(4, 0.05));
    });

    test('великий масив, що виходить за межі, обрізається квадратом (не більше 25 км²)', () {
      final r = forestInSquare([zone('big', 'mixed', rect(-10, -10, 20, 20))], square);
      expect(r.forestKm2, closeTo(25, 0.1));
    });

    test('частковий перетин і «дірка» віднімається; поза квадратом — не рахується', () {
      final r = forestInSquare([
        zone('half', 'birch', rect(0, -1, 10, 2)), // у квадраті — 2.5×2 = 5 км²
        zone('holed', 'oak', rect(-2, 0.5, 1, 1.5), holes: [rect(-1.8, 0.7, 0.5, 0.5)]), // 1.5 − 0.25
        zone('far', 'pine', rect(20, 20, 2, 2)),
      ], square);
      expect(r.byType['birch'], closeTo(5, 0.05));
      expect(r.byType['oak'], closeTo(1.25, 0.05));
      expect(r.byType.containsKey('pine'), isFalse);
      final json = r.toJson();
      expect((json['types'] as List).first['forest_type'], 'birch');
    });

    test('лісів немає — 0', () {
      expect(forestInSquare(const [], square).forestKm2, 0);
    });
  });
}
