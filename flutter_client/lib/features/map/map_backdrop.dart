import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show rootBundle;
import 'package:latlong2/latlong.dart';

import 'package:flutter_client/data/models/geo.dart';
import 'package:flutter_client/features/map/region_camera.dart';

const mapBackdropAsset = 'assets/textures/forest_map_backdrop.png';
const mapBackdropLayer = 'app_backdrop_image';
const mapBackdropSource = 'app_backdrop_image_source';
const mapBackdropRasterSize = 256;
const mapBackdropPixelRatio = 0.5;
const mapBackdropOpacity = 1.0;

Future<Uint8List>? _cachedMapBackdrop;

/// Завантажує компактний повторюваний офлайн-патерн для простору поза областю.
///
/// MapLibre повторює fill-pattern на всій масці, тому фон не має прямокутного
/// краю й не відкриває великі розтягнуті фрагменти під час панорамування.
Future<Uint8List> buildMapBackdropPattern() =>
    _cachedMapBackdrop ??= _loadMapBackdropPattern();

Future<Uint8List> _loadMapBackdropPattern() async {
  final data = await rootBundle.load(mapBackdropAsset);
  if (data.lengthInBytes == 0) throw StateError('Map backdrop is empty');
  return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
}

// ─── Один сталий шар фону (PO 2026-12-10) ──────────────────────────────────
//
// `fill-pattern` MapLibre малює плитку в екранних пікселях: між цілими масштабами вона
// розтягується, а на кожному цілому (9, 10, 11…) перемикається назад з перетіканням —
// на телефоні це виглядало як 3–4 різні фони, що змінюються при наближенні. Тому той самий
// малюнок складаємо в ОДНЕ полотно, прив'язане до землі навколо області: воно
// наближається разом з картою, нічого не перемикається й не зникає. Компроміс (погоджено
// PO): на великому наближенні фон за межею м'якший (картинку просто збільшено).

/// Найбільша сторона полотна (пікселі): ≤ 16 МіБ RGBA навіть у найгіршому випадку.
const mapBackdropMaxCanvas = 2048;

/// Запас навколо того, що видно на найменшому масштабі (частка ширини/висоти огляду).
const mapBackdropMargin = 0.25;

/// Де лежить полотно фону (Web Mercator, частки світу 0…1; y — на південь) і його розмір.
/// [repeat] — пікселів полотна на один повтор малюнка.
typedef MapBackdropLayout = ({
  double west,
  double north,
  double east,
  double south,
  int width,
  int height,
  double repeat,
});

({double x, double y}) _mercator(LatLng p) {
  final lat = p.latitude.clamp(-85.05112878, 85.05112878) * math.pi / 180;
  return (x: (p.longitude + 180) / 360, y: (1 - math.log(math.tan(lat) + 1 / math.cos(lat)) / math.pi) / 2);
}

LatLng _unmercator(double x, double y) {
  final n = math.pi - 2 * math.pi * y;
  return LatLng(180 / math.pi * math.atan(0.5 * (math.exp(n) - math.exp(-n))), x * 360 - 180);
}

/// Розклад полотна для області [bounds] на екрані [screen].
///
/// * Покриває все, що можна побачити: камера не віддаляється далі «вся область на екрані»
///   (`fitRegion`), тож беремо цей огляд — у портреті й у ландшафті — плюс [mapBackdropMargin].
/// * Щільність — як у колишнього патерна на стартовому огляді: один повтор малюнка
///   (256 px) = 512 логічних пікселів екрана ([mapBackdropRasterSize] / [mapBackdropPixelRatio]).
MapBackdropLayout mapBackdropLayout(GeoBounds bounds, ui.Size screen) {
  final portrait = screen.width > 0 && screen.height > 0 ? screen : const ui.Size(400, 800);
  final landscape = ui.Size(portrait.height, portrait.width);
  var west = double.infinity, north = double.infinity, east = -double.infinity, south = -double.infinity;
  void include(({double x, double y}) p) {
    west = math.min(west, p.x);
    east = math.max(east, p.x);
    north = math.min(north, p.y);
    south = math.max(south, p.y);
  }

  include(_mercator(bounds.southWest));
  include(_mercator(bounds.northEast));
  for (final size in [portrait, landscape]) {
    final fit = fitRegion(bounds, size);
    final view = visibleExtent(fit.center, fit.zoom, size);
    include(_mercator(view.southWest));
    include(_mercator(view.northEast));
  }
  final mx = (east - west) * mapBackdropMargin, my = (south - north) * mapBackdropMargin;
  west -= mx;
  east += mx;
  north -= my;
  south += my;

  // Частка світу на один повтор малюнка на стартовому (портретному) огляді.
  final zoom = fitRegion(bounds, portrait).zoom;
  final repeatWorld = mapBackdropRasterSize / mapBackdropPixelRatio / (mapLibreWorldSize * math.pow(2, zoom));
  var pxPerWorld = mapBackdropRasterSize / repeatWorld;
  final longest = math.max(east - west, south - north) * pxPerWorld;
  if (longest > mapBackdropMaxCanvas) pxPerWorld *= mapBackdropMaxCanvas / longest;
  return (
    west: west,
    north: north,
    east: east,
    south: south,
    width: math.max(1, ((east - west) * pxPerWorld).round()),
    height: math.max(1, ((south - north) * pxPerWorld).round()),
    repeat: repeatWorld * pxPerWorld,
  );
}

/// Кути полотна для `addImageSource` (lon/lat): північний захід і південний схід.
({LatLng northWest, LatLng southEast}) mapBackdropCorners(MapBackdropLayout l) =>
    (northWest: _unmercator(l.west, l.north), southEast: _unmercator(l.east, l.south));

/// Готове полотно фону (PNG) і його розклад.
typedef MapBackdropImage = ({Uint8List png, MapBackdropLayout layout});

final Map<String, Future<MapBackdropImage>> _backdropCache = {};

/// Складає малюнок-патерн в одне полотно ([mapBackdropLayout]). Кешується на сесію.
Future<MapBackdropImage> buildMapBackdropImage(GeoBounds bounds, ui.Size screen) {
  final layout = mapBackdropLayout(bounds, screen);
  final key = '${layout.west},${layout.north},${layout.east},${layout.south},${layout.width}x${layout.height}';
  return _backdropCache[key] ??= _paintBackdrop(layout).catchError((Object e) {
    _backdropCache.remove(key);
    throw e;
  });
}

Future<MapBackdropImage> _paintBackdrop(MapBackdropLayout layout) async {
  final codec = await ui.instantiateImageCodec(await buildMapBackdropPattern());
  final tile = (await codec.getNextFrame()).image;
  codec.dispose();
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  final pxPerWorld = layout.width / (layout.east - layout.west);
  final repeat = layout.repeat;
  // Плитки — від нуля світу, тож малюнок однаковий незалежно від розкладу полотна.
  final scale = repeat / tile.width;
  final x0 = (layout.west * pxPerWorld / repeat).floor() * repeat - layout.west * pxPerWorld;
  final y0 = (layout.north * pxPerWorld / repeat).floor() * repeat - layout.north * pxPerWorld;
  // Один повторюваний шейдер на все полотно — без швів між плитками (окремі drawImage з
  // дробовим зсувом лишали світлі лінії на стиках).
  final matrix = Float64List.fromList([scale, 0, 0, 0, 0, scale, 0, 0, 0, 0, 1, 0, x0, y0, 0, 1]);
  final paint = ui.Paint()
    ..filterQuality = ui.FilterQuality.low
    ..shader = ui.ImageShader(tile, ui.TileMode.repeated, ui.TileMode.repeated, matrix);
  canvas.drawRect(ui.Rect.fromLTWH(0, 0, layout.width.toDouble(), layout.height.toDouble()), paint);
  final picture = recorder.endRecording();
  final image = await picture.toImage(layout.width, layout.height);
  picture.dispose();
  tile.dispose();
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  if (bytes == null) throw StateError('Map backdrop could not be encoded');
  return (png: bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes), layout: layout);
}
