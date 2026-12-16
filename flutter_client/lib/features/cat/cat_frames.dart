import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Відкрити анімований WebP кліпу (у тестах — підміна).
typedef CatCodecLoader = Future<ui.Codec> Function(String asset);

Future<ui.Codec> catAssetCodec(String asset) async {
  final data = await rootBundle.load(asset);
  final buffer = await ui.ImmutableBuffer.fromUint8List(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
  return ui.instantiateImageCodecFromBuffer(buffer);
}

/// Кадри кота: кліп розкодовується по кадру, по черзі (у пам'яті — лише поточний), як грає мозок кота.
/// Кадри йдуть уперед і по колу, тож назад не треба; новий кліп — новий декодер.
class CatFrames extends ChangeNotifier {
  CatFrames({CatCodecLoader? load}) : _load = load ?? catAssetCodec;

  final CatCodecLoader _load;
  String? _asset;
  ui.Codec? _codec;
  int _next = 0;
  bool _busy = false;
  bool _disposed = false;
  String? _wantAsset;
  int _wantFrame = 0;

  ui.Image? _image;
  String? _imageAsset;
  int _imageFrame = -1;

  /// Останній готовий кадр (може бути попереднім, поки новий розкодовується).
  ui.Image? get image => _image;

  /// Кліп і номер кадру, що зараз у [image].
  (String?, int) get shown => (_imageAsset, _imageFrame);

  void request(String asset, int frame) {
    if (asset == _imageAsset && frame == _imageFrame) return;
    _wantAsset = asset;
    _wantFrame = frame;
    unawaited(_pump());
  }

  Future<void> _pump() async {
    if (_busy) return;
    _busy = true;
    try {
      while (!_disposed && _wantAsset != null && (_wantAsset != _imageAsset || _wantFrame != _imageFrame)) {
        final asset = _wantAsset!;
        final frame = _wantFrame;
        if (asset != _asset || _codec == null || frame < _next && _next - frame < 3) {
          // інший кліп (або кліп почався знову з кадру трохи позаду) — новий декодер
          _codec?.dispose();
          _codec = await _load(asset);
          _asset = asset;
          _next = 0;
          if (_disposed) return;
        }
        final codec = _codec!;
        final n = codec.frameCount;
        var steps = ((frame - _next) % n + n) % n;
        ui.Image? img;
        while (true) {
          final fi = await codec.getNextFrame();
          _next = (_next + 1) % n;
          if (steps == 0) {
            img = fi.image;
            break;
          }
          fi.image.dispose();
          steps--;
        }
        if (_disposed) {
          img.dispose();
          return;
        }
        _image?.dispose();
        _image = img;
        _imageAsset = asset;
        _imageFrame = frame;
        notifyListeners();
      }
    } catch (e) {
      debugPrint('cat frames: $e');
    } finally {
      _busy = false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _codec?.dispose();
    _image?.dispose();
    _image = null;
    super.dispose();
  }
}
