import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;

import 'package:flutter_client/features/recognize/ai_model.dart' show AiModelManifest, kEncoderFile;

/// «Чи є на фото гриб» — лінійний критерій на векторі тієї ж моделі, що й розпізнавання (ADR-018 §18.4).
///
/// Порівняння з текстом («не гриб») пропускало більшість звичайних фото, тому ваги навчено на фото;
/// як саме й з якою точністю — `scripts/mushroom_gate/README.md`.
class MushroomGate {
  const MushroomGate({required this.model, this.encoderSha256 = '', required this.weights, required this.bias, required this.notBelow, required this.sureFrom});

  factory MushroomGate.fromJson(Map<String, dynamic> j) => MushroomGate(
        model: j['model'] as String,
        encoderSha256: j['encoder_sha256'] as String,
        weights: base64Decode(j['weights_f32'] as String).buffer.asFloat32List(),
        bias: (j['bias'] as num).toDouble(),
        notBelow: (j['not_below'] as num).toDouble(),
        sureFrom: (j['sure_from'] as num).toDouble(),
      );

  static Future<MushroomGate> load() async =>
      MushroomGate.fromJson(jsonDecode(await rootBundle.loadString('assets/ai/mushroom_gate.json')) as Map<String, dynamic>);

  /// Модель, на векторах якої навчено ваги: для іншої вони не мають сенсу.
  final String model;

  /// Файл кодувальника, на якому навчали ваги.
  final String encoderSha256;
  final Float32List weights;
  final double bias;

  /// Нижче — «не гриб»; від [sureFrom] — гриб; між ними — «не впевнений».
  final double notBelow, sureFrom;

  /// Лише той самий файл кодувальника: назва моделі не доказ — перенавчена чи інакше стиснута дає інші вектори.
  bool fits(AiModelManifest manifest, int dim) =>
      dim == weights.length && manifest.files.any((f) => f.name == kEncoderFile && f.sha256 == encoderSha256);

  double score(Float32List vector) {
    var dot = 0.0, norm = 0.0;
    for (var i = 0; i < vector.length; i++) {
      dot += vector[i] * weights[i];
      norm += vector[i] * vector[i];
    }
    return bias + (norm == 0 ? 0 : dot / math.sqrt(norm));
  }
}
