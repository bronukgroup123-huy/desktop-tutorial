import 'package:flutter_client/data/models/geo.dart';

/// Стиль офлайн карти області для MapLibre (ADR-020) — власний, компактний, під грибника.
///
/// Карту малює MapLibre Native на відеокарті телефона (плавне наближення, підписи без
/// накладань); дані — файл офлайн карти (PMTiles) і шрифт — з телефона, без інтернету.
///
/// * Ліси OSM підкладки не малюються — замість них шар `forests`: наші ліси з типами й
///   кольорами (ADR-015 §15.5), вбудовані у файл офлайн карти; під дорогами й підписами.
/// * Усі підписи в одному форматі: той самий шрифт, темний текст з білою обвідкою; річки —
///   тим самим шрифтом, лише синім. Назва — українська (`name:uk`), інакше `name`.
/// * Підписи за масштабом: міста — з z6, селища — з z9, села — з z11, хутори — з z13;
///   річки — з z11, струмки й канали — з z14; вулиці — з z14.
/// * Поверх карти — шари застосунку (дані оновлює екран карти через GeoJSON-джерела):
///   маска «поза областю», ділянки аналізу, квадрат нової ділянки, тук-туки, позначка
///   визначника лісу.
///
/// Дані: © OpenStreetMap contributors (ODbL); схема OpenMapTiles; шрифт Noto Sans (SIL OFL 1.1).

const basemapSource = 'openmaptiles';

/// Назва шрифту в стилі = назва теки з гліфами на телефоні (див. offline_glyphs.dart).
const glyphFontStack = 'Noto';

/// GeoJSON-джерела, які оновлює екран карти.
abstract final class MapSources {
  static const areas = 'app_areas';
  static const analysis = 'app_analysis';
  static const picks = 'app_picks';
  static const forestPin = 'app_forest_pin';

  /// Похід (ADR-022 §22.3 п.4): маршрут — лінія й точки; трек — пройдений шлях.
  static const route = 'app_route';
  static const track = 'app_track';

  /// Походи друзів, де я Наглядач (ADR-022 §22.2): маршрут, трек, останнє місце.
  static const watched = 'app_watched';
}

/// Шари, по яких обробляється тап.
abstract final class MapLayers {
  static const picks = 'app_picks';
  static const areaLabels = 'app_area_labels';

  /// Точки від друзів: золоте світіння на землі під значком, що «дихає» (PO 2026-12-19).
  static const sharedGlow = 'app_picks_shared_glow';

  /// «Показати на карті»: кільця, що розходяться від підсвіченої точки.
  static const focusRing = 'app_pick_focus_ring';
}

/// Колір світіння точок від друзів — латунь і мед хатинки.
const kSharedGlowColor = '#f2b33d';

const _font = [glyphFontStack];
const _textColor = '#2f3a33';
const _waterText = '#3a6f96';
const _halo = '#ffffff';
const _darkGreen = '#14532d';
const _orange = '#d97706';
const _maskColor = '#e4ead9';
const _groundColor = '#f3f1ec';

/// Назва українською; якщо її немає — назва з OpenStreetMap.
const List<Object> _name = [
  'coalesce',
  ['get', 'name:uk'],
  ['get', 'name'],
];

const Map<String, dynamic> emptyFeatureCollection = {'type': 'FeatureCollection', 'features': <Object>[]};

List<Object> _zoomSize(num z1, num s1, num z2, num s2) => [
      'interpolate',
      ['linear'],
      ['zoom'],
      z1,
      s1,
      z2,
      s2,
    ];

Map<String, dynamic> _line(
  String id,
  String layer,
  List<Object> filter, {
  required num minzoom,
  required String color,
  required List<Object> width,
  List<num>? dash,
}) =>
    {
      'id': id,
      'type': 'line',
      'source': basemapSource,
      'source-layer': layer,
      'minzoom': minzoom,
      'filter': filter,
      'layout': {'line-cap': 'round', 'line-join': 'round'},
      'paint': {
        'line-color': color,
        'line-width': width,
        if (dash != null) 'line-dasharray': dash,
      },
    };

Map<String, dynamic> _label(
  String id,
  String layer,
  List<Object> filter, {
  required num minzoom,
  required List<Object> size,
  String color = _textColor,
  bool alongLine = false,
}) =>
    {
      'id': id,
      'type': 'symbol',
      'source': basemapSource,
      'source-layer': layer,
      'minzoom': minzoom,
      'filter': filter,
      'layout': {
        'text-field': _name,
        'text-font': _font,
        'text-size': size,
        if (alongLine) 'symbol-placement': 'line',
        if (!alongLine) 'text-max-width': 8,
      },
      'paint': {'text-color': color, 'text-halo-color': _halo, 'text-halo-width': 1.4},
    };

/// Світ із «дірками» на місці області — усе поза областю притінене.
Map<String, dynamic> regionMaskGeoJson(List<GeoPolygon> region) => {
      'type': 'Feature',
      'properties': <String, Object>{},
      'geometry': {
        'type': 'Polygon',
        'coordinates': [
          [
            [-180, -85],
            [180, -85],
            [180, 85],
            [-180, 85],
            [-180, -85],
          ],
          for (final p in region) [for (final c in p.outer) [c.longitude, c.latitude]],
        ],
      },
    };

/// Область без «дірок» (як і маска): світла «земля», що закриває фон-полотно всередині області.
Map<String, dynamic> regionGroundGeoJson(List<GeoPolygon> region) => {
      'type': 'Feature',
      'properties': <String, Object>{},
      'geometry': {
        'type': 'MultiPolygon',
        'coordinates': [
          for (final p in region)
            [
              [for (final c in p.outer) [c.longitude, c.latitude]],
            ],
        ],
      },
    };

/// Шари під даними карти (PO 2026-12-10 — один сталий фон): поза областю — шавлієва заливка
/// як запасний варіант; над нею map_screen кладе фон-полотно, а «земля» області закриває
/// його всередині, тож дані області лежать на звичайному світлому тлі.
List<Map<String, dynamic>> regionGroundLayers() => [
      {
        'id': 'app_mask',
        'type': 'fill',
        'source': 'app_mask',
        'paint': {'fill-color': _maskColor, 'fill-opacity': 0.92},
      },
      {
        'id': regionGroundLayer,
        'type': 'fill',
        'source': regionGroundSource,
        'paint': {'fill-color': _groundColor},
      },
    ];

/// М'яка тінь під областю (лише зі шпалерами): карта ніби висить над фоном. Розмита лінія
/// по межі, зсунута вниз у пікселях екрана — однакова на будь-якому наближенні; внутрішню
/// половину закриває «земля» області.
Map<String, dynamic> regionShadowLayer() => {
      'id': regionShadowLayerId,
      'type': 'line',
      'source': regionGroundSource,
      'layout': {'line-join': 'round'},
      'paint': {
        'line-color': '#1f3a2a',
        'line-width': 18,
        'line-blur': 16,
        'line-opacity': 0.35,
        'line-translate': [0, 8],
      },
    };

/// Стиль офлайн карти: [pmtilesPath] — файл карти області на телефоні, [glyphsDir] — тека
/// з гліфами шрифту, [region] — кордон області (маска «поза областю»).
///
/// [transparentOutside] — поза областю карта прозора (без тла й шавлієвої заливки): там видно
/// шпалери за картою (`MapWallpaper`, Android `translucentTextureView`); «земля» області лишається.
Map<String, dynamic> offlineMapStyle({
  required String pmtilesPath,
  required String glyphsDir,
  required List<GeoPolygon> region,
  bool transparentOutside = false,
}) => {
      'version': 8,
      'name': 'mushroom-radar-offline',
      'glyphs': 'file://$glyphsDir/{fontstack}/{range}.pbf',
      'sources': {
        basemapSource: {
          'type': 'vector',
          'url': 'pmtiles://file://$pmtilesPath',
          'attribution': '© OpenStreetMap contributors',
        },
        'app_mask': {'type': 'geojson', 'data': regionMaskGeoJson(region)},
        regionGroundSource: {'type': 'geojson', 'data': regionGroundGeoJson(region)},
        MapSources.areas: {'type': 'geojson', 'data': emptyFeatureCollection},
        MapSources.analysis: {'type': 'geojson', 'data': emptyFeatureCollection},
        MapSources.picks: {'type': 'geojson', 'data': emptyFeatureCollection},
        MapSources.forestPin: {'type': 'geojson', 'data': emptyFeatureCollection},
        MapSources.route: {'type': 'geojson', 'data': emptyFeatureCollection},
        MapSources.track: {'type': 'geojson', 'data': emptyFeatureCollection},
        MapSources.watched: {'type': 'geojson', 'data': emptyFeatureCollection},
      },
      'layers': [
        // Знизу: тло → шавлієва заливка поза областю (запасна, якщо фон не завантажився) →
        // [фон-полотно, додає map_screen] → світла «земля» області → дані карти → шари застосунку.
        if (!transparentOutside) ...basemapLayers().take(1),
        if (transparentOutside) regionShadowLayer(),
        ...regionGroundLayers().where((l) => !transparentOutside || l['id'] != 'app_mask'),
        ...basemapLayers().skip(1),
        ...appLayers(),
      ],
    };

/// Шари карти-підкладки (дані — з файлу офлайн карти).
List<Map<String, dynamic>> basemapLayers() => [
      {
        'id': 'background',
        'type': 'background',
        'paint': {'background-color': _groundColor},
      },
      // ─── Площі ───────────────────────────────────────────────────────────
      {
        'id': 'landcover_fields',
        'type': 'fill',
        'source': basemapSource,
        'source-layer': 'landcover',
        'filter': ['in', 'class', 'farmland', 'grass'],
        'paint': {'fill-color': '#eef0e2'},
      },
      {
        'id': 'landcover_wetland',
        'type': 'fill',
        'source': basemapSource,
        'source-layer': 'landcover',
        'minzoom': 9,
        'filter': ['==', 'class', 'wetland'],
        'paint': {'fill-color': '#e2ebe3'},
      },
      {
        'id': 'landuse_residential',
        'type': 'fill',
        'source': basemapSource,
        'source-layer': 'landuse',
        'minzoom': 8,
        'filter': ['in', 'class', 'residential', 'suburb', 'neighbourhood', 'commercial', 'industrial'],
        'paint': {'fill-color': '#e7e3dd'},
      },
      {
        'id': 'water',
        'type': 'fill',
        'source': basemapSource,
        'source-layer': 'water',
        'paint': {'fill-color': '#a9cbe0'},
      },
      // ─── Наші ліси з типами (колір — із файлу лісів) ───────────────────────
      {
        'id': 'forests',
        'type': 'fill',
        'source': basemapSource,
        'source-layer': 'forests',
        'paint': {
          'fill-color': ['coalesce', ['get', 'type_color'], '#b0bec5'],
          'fill-opacity': 0.55,
        },
      },
      {
        'id': 'forests_outline',
        'type': 'line',
        'source': basemapSource,
        'source-layer': 'forests',
        'minzoom': 12,
        'paint': {
          'line-color': ['coalesce', ['get', 'type_color'], '#b0bec5'],
          'line-width': 0.8,
        },
      },
      // ─── Річки ───────────────────────────────────────────────────────────
      _line('waterway_river', 'waterway', ['==', 'class', 'river'],
          minzoom: 8, color: '#8fbbd8', width: _zoomSize(8, 0.8, 14, 2.4)),
      _line('waterway_other', 'waterway', ['in', 'class', 'stream', 'canal', 'drain', 'ditch'],
          minzoom: 12, color: '#a3c7df', width: _zoomSize(12, 0.5, 14, 1.0)),
      // ─── Дороги ──────────────────────────────────────────────────────────
      _line('rail', 'transportation', ['==', 'class', 'rail'],
          minzoom: 10, color: '#b6b0a8', width: _zoomSize(10, 0.6, 14, 1.2)),
      _line('road_track', 'transportation', ['in', 'class', 'track', 'path'],
          minzoom: 13, color: '#a88f73', width: _zoomSize(13, 0.6, 15, 1.2), dash: [2, 1.5]),
      _line('road_minor', 'transportation', ['in', 'class', 'minor', 'service'],
          minzoom: 12, color: '#d6cfc4', width: _zoomSize(12, 0.6, 15, 2.5)),
      _line('road_secondary', 'transportation', ['in', 'class', 'secondary', 'tertiary'],
          minzoom: 9, color: '#f3dca3', width: _zoomSize(9, 0.7, 15, 3.5)),
      _line('road_primary', 'transportation', ['==', 'class', 'primary'],
          minzoom: 7, color: '#efc57c', width: _zoomSize(7, 0.8, 15, 4)),
      _line('road_trunk', 'transportation', ['in', 'class', 'motorway', 'trunk'],
          minzoom: 5, color: '#e9a95e', width: _zoomSize(5, 0.8, 15, 4.5)),
      // ─── Кордон країни ───────────────────────────────────────────────────
      _line('boundary_country', 'boundary', ['==', 'admin_level', 2],
          minzoom: 0, color: '#8a8a8a', width: _zoomSize(5, 1, 12, 2), dash: [3, 2]),
      // ─── Підписи (усі — одного формату) ──────────────────────────────────
      _label('label_road', 'transportation_name', ['has', 'name'],
          minzoom: 14, size: _zoomSize(14, 10, 17, 12), alongLine: true),
      _label('label_river', 'waterway', ['==', 'class', 'river'],
          minzoom: 11, size: _zoomSize(11, 10.5, 15, 12.5), color: _waterText, alongLine: true),
      _label('label_stream', 'waterway', ['!=', 'class', 'river'],
          minzoom: 14, size: _zoomSize(14, 10, 17, 11.5), color: _waterText, alongLine: true),
      _label('label_lake', 'water_name', ['has', 'name'],
          minzoom: 12, size: _zoomSize(12, 10.5, 16, 12.5), color: _waterText),
      _label('label_hamlet', 'place',
          ['in', 'class', 'hamlet', 'isolated_dwelling', 'locality', 'suburb', 'neighbourhood', 'quarter'],
          minzoom: 13, size: _zoomSize(13, 10.5, 16, 12.5)),
      _label('label_village', 'place', ['==', 'class', 'village'], minzoom: 11, size: _zoomSize(11, 11, 15, 13.5)),
      _label('label_town', 'place', ['==', 'class', 'town'], minzoom: 9, size: _zoomSize(9, 12, 14, 15)),
      _label('label_city', 'place', ['==', 'class', 'city'], minzoom: 6, size: _zoomSize(6, 13, 12, 17)),
    ];

/// Ідентифікатори контуру області потрібні також для правильного порядку
/// декоративної підкладки, яку додаємо після завантаження стилю.
const regionBorderHaloLayer = 'app_region_border_halo';
const regionGroundSource = 'app_region';
const regionGroundLayer = 'app_region_ground';
const regionShadowLayerId = 'app_region_shadow';
const regionBorderLayer = 'app_region_border';

/// Шари застосунку поверх карти.
List<Map<String, dynamic>> appLayers() => [
      // Межа області — темно-зеленою лінією на світлому halo (фон поза областю — під картою).
      {
        'id': regionBorderHaloLayer,
        'type': 'line',
        'source': 'app_mask',
        // Світла обводка відділяє кордон і від темного лісу, і від доріг.
        'paint': {'line-color': '#f3f1ec', 'line-width': 6, 'line-opacity': 0.96},
      },
      {
        'id': regionBorderLayer,
        'type': 'line',
        'source': 'app_mask',
        // Темно-зелена брендова лінія лишається контрастною на світлому halo.
        'paint': {'line-color': _darkGreen, 'line-width': 3.25},
      },
      // Ділянки аналізу — пунктирні квадрати з підписом «Ділянка N · прогноз».
      {
        'id': 'app_areas_fill',
        'type': 'fill',
        'source': MapSources.areas,
        'filter': ['==', '\$type', 'Polygon'],
        'paint': {'fill-color': _darkGreen, 'fill-opacity': 0.06},
      },
      {
        'id': 'app_areas_line',
        'type': 'line',
        'source': MapSources.areas,
        'filter': ['==', '\$type', 'Polygon'],
        'paint': {
          'line-color': _darkGreen,
          'line-width': 2,
          'line-dasharray': [3, 2],
        },
      },
      {
        'id': MapLayers.areaLabels,
        'type': 'symbol',
        'source': MapSources.areas,
        'filter': ['==', '\$type', 'Point'],
        'layout': {
          'text-field': ['get', 'label'],
          'text-font': _font,
          'text-size': 13,
          'text-anchor': 'bottom-left',
          'text-offset': [0.3, -0.3],
          'text-allow-overlap': true,
        },
        'paint': {'text-color': '#ffffff', 'text-halo-color': _darkGreen, 'text-halo-width': 3},
      },
      // Нова ділянка (режим «Аналіз ділянки»).
      {
        'id': 'app_analysis_fill',
        'type': 'fill',
        'source': MapSources.analysis,
        'paint': {'fill-color': _orange, 'fill-opacity': 0.18},
      },
      {
        'id': 'app_analysis_line',
        'type': 'line',
        'source': MapSources.analysis,
        'paint': {'line-color': _orange, 'line-width': 2.5},
      },
      // Визначник лісу: позначка там, де торкнулися (колір — типу лісу).
      {
        'id': 'app_forest_pin',
        'type': 'circle',
        'source': MapSources.forestPin,
        'paint': {
          'circle-radius': 7,
          'circle-color': ['get', 'color'],
          'circle-stroke-color': '#ffffff',
          'circle-stroke-width': 2.5,
        },
      },
      // Похід: пройдений трек — суцільна синя лінія; маршрут — помаранчевий пунктир і точки
      // (старт — зелена, підписи «Старт», «Точка 1»…).
      {
        'id': 'app_track_line',
        'type': 'line',
        'source': MapSources.track,
        'layout': {'line-cap': 'round', 'line-join': 'round'},
        'paint': {'line-color': '#1e6091', 'line-width': 4, 'line-opacity': 0.85},
      },
      {
        'id': 'app_route_line',
        'type': 'line',
        'source': MapSources.route,
        'filter': ['==', '\$type', 'LineString'],
        'paint': {
          'line-color': _orange,
          'line-width': 3,
          'line-dasharray': [2, 1.5],
        },
      },
      {
        'id': 'app_route_points',
        'type': 'circle',
        'source': MapSources.route,
        'filter': ['==', '\$type', 'Point'],
        'paint': {
          'circle-radius': 7,
          'circle-color': ['case', ['==', ['get', 'start'], true], '#2e7d32', _orange],
          'circle-stroke-color': '#ffffff',
          'circle-stroke-width': 2.5,
        },
      },
      {
        'id': 'app_route_labels',
        'type': 'symbol',
        'source': MapSources.route,
        'filter': ['==', '\$type', 'Point'],
        'layout': {
          'text-field': ['get', 'label'],
          'text-font': _font,
          'text-size': 12,
          'text-anchor': 'top',
          'text-offset': [0, 0.9],
          'text-allow-overlap': true,
        },
        'paint': {'text-color': _textColor, 'text-halo-color': _halo, 'text-halo-width': 2},
      },
      // Наглядач: похід друга — фіолетовий маршрут пунктиром і трек, останнє місце з ніком;
      // тривога (немає відповіді / SOS) — червоним.
      {
        'id': 'app_watched_route',
        'type': 'line',
        'source': MapSources.watched,
        'filter': ['==', ['get', 'kind'], 'route'],
        'paint': {'line-color': '#7c3aed', 'line-width': 2.5, 'line-dasharray': [2, 1.5], 'line-opacity': 0.8},
      },
      {
        'id': 'app_watched_track',
        'type': 'line',
        'source': MapSources.watched,
        'filter': ['==', ['get', 'kind'], 'track'],
        'layout': {'line-cap': 'round', 'line-join': 'round'},
        'paint': {'line-color': ['case', ['==', ['get', 'alarm'], true], '#c62828', '#6d28d9'], 'line-width': 4, 'line-opacity': 0.9},
      },
      {
        'id': 'app_watched_last',
        'type': 'circle',
        'source': MapSources.watched,
        'filter': ['==', ['get', 'kind'], 'last'],
        'paint': {
          'circle-radius': 9,
          'circle-color': ['case', ['==', ['get', 'alarm'], true], '#c62828', '#6d28d9'],
          'circle-stroke-color': '#ffffff',
          'circle-stroke-width': 3,
        },
      },
      {
        'id': 'app_watched_label',
        'type': 'symbol',
        'source': MapSources.watched,
        'filter': ['==', ['get', 'kind'], 'last'],
        'layout': {
          'text-field': ['get', 'label'],
          'text-font': _font,
          'text-size': 13,
          'text-anchor': 'top',
          'text-offset': [0, 1.0],
          'text-allow-overlap': true,
        },
        'paint': {'text-color': '#4c1d95', 'text-halo-color': _halo, 'text-halo-width': 2},
      },
      // Під точками від друзів — золоте світіння (екран карти змушує його «дихати»).
      {
        'id': MapLayers.sharedGlow,
        'type': 'circle',
        'source': MapSources.picks,
        'filter': ['==', ['get', 'shared'], true],
        'paint': {
          'circle-color': kSharedGlowColor,
          'circle-radius': 18,
          'circle-opacity': 0.6,
          'circle-blur': 0.55,
          'circle-translate': [0, -6],
          'circle-pitch-alignment': 'map',
        },
      },
      // Кільця підсвіченої точки — фільтр і розмір задає екран карти.
      {
        'id': MapLayers.focusRing,
        'type': 'circle',
        'source': MapSources.picks,
        'filter': ['==', ['get', 'pick_id'], ''],
        'paint': {
          'circle-color': kSharedGlowColor,
          'circle-opacity': 0,
          'circle-radius': 12,
          'circle-stroke-color': kSharedGlowColor,
          'circle-stroke-width': 3.5,
          'circle-stroke-opacity': 0,
          'circle-translate': [0, -6],
          'circle-pitch-alignment': 'map',
        },
      },
      // Тук-туки: значок гриба (картинку додає екран карти; ім'я — у властивості `icon`).
      {
        'id': MapLayers.picks,
        'type': 'symbol',
        'source': MapSources.picks,
        'layout': {
          'icon-image': ['get', 'icon'],
          'icon-anchor': 'bottom',
          'icon-allow-overlap': true,
          'icon-ignore-placement': true,
        },
      },
    ];


/// Маршрут походу для карти: лінія через точки + точки з підписами.
/// [path] — лінія маршруту стежками (ADR-022 §22.7); без неї — прямі між точками.
Map<String, dynamic> routeGeoJson(List<({double lat, double lng, String label})> route, {List<({double lat, double lng})>? path}) => {
      'type': 'FeatureCollection',
      'features': [
        if ((path?.length ?? route.length) > 1)
          {
            'type': 'Feature',
            'properties': <String, Object>{},
            'geometry': {
              'type': 'LineString',
              'coordinates': [for (final p in path ?? [for (final r in route) (lat: r.lat, lng: r.lng)]) [p.lng, p.lat]],
            },
          },
        for (final (i, p) in route.indexed)
          {
            'type': 'Feature',
            'properties': {'label': p.label, 'start': i == 0},
            'geometry': {'type': 'Point', 'coordinates': [p.lng, p.lat]},
          },
      ],
    };

/// Пройдений трек для карти.
Map<String, dynamic> trackGeoJson(List<({double lat, double lng})> track) => track.length < 2
    ? emptyFeatureCollection
    : {
        'type': 'FeatureCollection',
        'features': [
          {
            'type': 'Feature',
            'properties': <String, Object>{},
            'geometry': {
              'type': 'LineString',
              'coordinates': [for (final p in track) [p.lng, p.lat]],
            },
          },
        ],
      };

/// Походи друзів для карти Наглядача: маршрут, трек (без точок з поганою точністю GPS) і
/// останнє місце з підписом «@нік · статус».
Map<String, dynamic> watchedGeoJson(
  List<({String handle, String status, bool alarm, List<({double lat, double lng})> route, List<({double lat, double lng})> track, ({double lat, double lng})? last})> hikes,
) =>
    {
      'type': 'FeatureCollection',
      'features': [
        for (final h in hikes) ...[
          if (h.route.length > 1)
            {
              'type': 'Feature',
              'properties': {'kind': 'route'},
              'geometry': {'type': 'LineString', 'coordinates': [for (final p in h.route) [p.lng, p.lat]]},
            },
          if (h.track.length > 1)
            {
              'type': 'Feature',
              'properties': {'kind': 'track', 'alarm': h.alarm},
              'geometry': {'type': 'LineString', 'coordinates': [for (final p in h.track) [p.lng, p.lat]]},
            },
          if (h.last != null)
            {
              'type': 'Feature',
              'properties': {'kind': 'last', 'alarm': h.alarm, 'label': '@${h.handle} · ${h.status}'},
              'geometry': {'type': 'Point', 'coordinates': [h.last!.lng, h.last!.lat]},
            },
        ],
      ],
    };
