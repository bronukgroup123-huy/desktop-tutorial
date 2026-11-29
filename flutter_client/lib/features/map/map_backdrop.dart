import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;

const mapBackdropAsset = 'assets/textures/forest_map_backdrop.png';
const mapBackdropPattern = 'app_backdrop_pattern';
const mapBackdropLayer = 'app_backdrop_image';
const mapBackdropRasterSize = 256;
const mapBackdropPixelRatio = 0.5;
const mapBackdropOpacity = 0.74;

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
