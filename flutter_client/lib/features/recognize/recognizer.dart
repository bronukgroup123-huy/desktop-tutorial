import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as img;
import 'package:onnxruntime/onnxruntime.dart';
// The pinned FFI wrapper exposes OrtEnv but no public telemetry-disable method.
// ignore: implementation_imports
import 'package:onnxruntime/src/bindings/onnxruntime_bindings_generated.dart' as bg;

import 'package:flutter_client/features/recognize/ai_model.dart';
import 'package:flutter_client/features/recognize/mushroom_gate.dart';

/// Розпізнавання на телефоні (ADR-006): кодувальник зображень BioCLIP 2 (ONNX) перетворює фото на
/// вектор, а схожість із заздалегідь порахованими відбитками видів дає кандидатів. Фото нікуди не
/// відправляються. Користувачу — рівні («Найімовірніше / Можливо / Менш імовірно»), без відсотків.

/// Вид (або «не гриб») з labels.json.
class RecognitionLabel {
  const RecognitionLabel({required this.id, required this.latin, required this.name, required this.edibility, this.redListed = false, this.hasPhoto = false});

  factory RecognitionLabel.fromJson(Map<String, dynamic> j) => RecognitionLabel(
        id: j['id'] as String,
        latin: (j['latin'] as String?) ?? '',
        name: (j['name'] as String?) ?? '',
        edibility: (j['edibility'] as String?) ?? '',
        redListed: j['red_listed'] == true,
        hasPhoto: j['has_photo'] == true,
      );

  final String id, latin, name, edibility;
  final bool redListed, hasPhoto;

  bool get notMushroom => id == 'not_mushroom';
  bool get poisonous => edibility == 'poisonous' || edibility == 'deadly_poisonous';

  Map<String, dynamic> toJson() => {'id': id, 'latin': latin, 'name': name, 'edibility': edibility, 'red_listed': redListed, 'has_photo': hasPhoto};
}

enum Likelihood {
  likely('Найімовірніше'),
  possible('Можливо'),
  unlikely('Менш імовірно');

  const Likelihood(this.label);
  final String label;
}

class Candidate {
  const Candidate({required this.label, required this.likelihood});

  final RecognitionLabel label;
  final Likelihood likelihood;
}

/// Результат: «не гриб», «не вдалося визначити» або до трьох кандидатів рівнями.
class Recognition {
  const Recognition({required this.notMushroom, required this.candidates, this.unclear = false});

  final bool notMushroom;

  /// Модель не має впевненості навіть у першому кандидаті — видів не називаємо.
  final bool unclear;
  final List<Candidate> candidates;

  /// Серед схожих є отруйний — червона плашка зверху (ADR-006, «безпека першою»).
  RecognitionLabel? get dangerous => notMushroom ? null : candidates.where((c) => c.label.poisonous).map((c) => c.label).firstOrNull;
}

/// Що на фото: гриб, «не впевнений» або не гриб.
enum PhotoSubject { mushroom, unclear, notMushroom }

/// Відбитки видів: float16 (N×D) → Float32List.
Float32List decodeF16(Uint8List bytes) {
  final half = bytes.buffer.asUint16List(bytes.offsetInBytes, bytes.lengthInBytes ~/ 2);
  final out = Float32List(half.length);
  for (var i = 0; i < half.length; i++) {
    final h = half[i];
    final sign = (h & 0x8000) != 0 ? -1.0 : 1.0;
    final exp = (h >> 10) & 0x1f;
    final frac = h & 0x3ff;
    out[i] = exp == 0
        ? sign * math.pow(2, -14) * (frac / 1024)
        : exp == 31
            ? (frac == 0 ? sign * double.infinity : double.nan)
            : sign * math.pow(2, exp - 15) * (1 + frac / 1024);
  }
  return out;
}

/// Підготовка фото — як при збірці моделі (open_clip): поворот за EXIF, коротша сторона → [size]
/// (бікубічно), центральний квадрат, нормалізація; NCHW float32.
Float32List preprocessImage(Uint8List bytes, int size, List<double> mean, List<double> std) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) throw const FormatException('Не вдалося прочитати фото');
  final im = img.bakeOrientation(decoded);
  final scale = size / math.min(im.width, im.height);
  final resized = img.copyResize(im,
      width: math.max(size, (im.width * scale).round()),
      height: math.max(size, (im.height * scale).round()),
      interpolation: img.Interpolation.cubic);
  final crop = img.copyCrop(resized, x: (resized.width - size) ~/ 2, y: (resized.height - size) ~/ 2, width: size, height: size);
  final out = Float32List(3 * size * size);
  final plane = size * size;
  for (var y = 0; y < size; y++) {
    for (var x = 0; x < size; x++) {
      final p = crop.getPixel(x, y);
      final i = y * size + x;
      out[i] = (p.r / 255 - mean[0]) / std[0];
      out[plane + i] = (p.g / 255 - mean[1]) / std[1];
      out[2 * plane + i] = (p.b / 255 - mean[2]) / std[2];
    }
  }
  return out;
}

/// Рівень «Можливо». Якщо й перший кандидат нижче — це здогад навмання: «не вдалося визначити».
const kPossibleFrom = 0.12;

/// Кандидати за векторами фото: середній вектор кількох кадрів (шапка, ніжка, зріз), схожість з
/// відбитками, softmax. Імовірність «не гриб» — сума класів «не гриб».
Recognition rankSpecies(List<Float32List> photos, Float32List text, List<RecognitionLabel> labels, {double logitScale = 100}) {
  final dim = photos.first.length;
  if (labels.isEmpty || text.length != labels.length * dim) throw StateError('AI model files do not match');
  final mean = Float32List(dim);
  for (final e in photos) {
    for (var d = 0; d < dim; d++) {
      mean[d] += e[d];
    }
  }
  var norm = 0.0;
  for (final v in mean) {
    norm += v * v;
  }
  norm = math.sqrt(norm);
  final n = labels.length;
  final logits = List<double>.filled(n, 0);
  for (var k = 0; k < n; k++) {
    var s = 0.0;
    for (var d = 0; d < dim; d++) {
      s += text[k * dim + d] * mean[d];
    }
    logits[k] = logitScale * s / (norm == 0 ? 1 : norm);
  }
  final maxL = logits.reduce(math.max);
  final exps = [for (final l in logits) math.exp(l - maxL)];
  final sum = exps.reduce((a, b) => a + b);
  final probs = [for (final e in exps) e / sum];
  var notMushroom = 0.0;
  final species = <(int, double)>[];
  for (var k = 0; k < n; k++) {
    if (labels[k].notMushroom) {
      notMushroom += probs[k];
    } else {
      species.add((k, probs[k]));
    }
  }
  species.sort((a, b) => b.$2.compareTo(a.$2));
  if (notMushroom > 0.5 || (species.isNotEmpty && notMushroom > species.first.$2 * 2)) {
    return const Recognition(notMushroom: true, candidates: []);
  }
  final top = species.take(3).toList();
  // Заперечення порівняння, а не `<`: пошкоджений вектор (NaN) теж не впевненість.
  if (top.isEmpty || !(top.first.$2 >= kPossibleFrom)) {
    return const Recognition(notMushroom: false, unclear: true, candidates: []);
  }
  return Recognition(
    notMushroom: false,
    candidates: [
      for (final (i, (k, p)) in top.indexed)
        Candidate(
          label: labels[k],
          likelihood: i == 0
              ? (p >= 0.45 ? Likelihood.likely : Likelihood.possible)
              : (p >= kPossibleFrom ? Likelihood.possible : Likelihood.unlikely),
        ),
    ],
  );
}

/// Перетворення фото на вектор (у тестах — підміна без нативного рушія).
abstract class ImageEmbedder {
  Future<Float32List> embed(Float32List input, int size);
  void dispose();
}

class OrtEmbedder implements ImageEmbedder {
  OrtEmbedder(File model) {
    if (Platform.isAndroid && OrtEnv.version != '1.23.2') {
      throw StateError('Unexpected Android ONNX Runtime version');
    }
    final env = OrtEnv.instance;
    env.init();
    // Fail before opening the local model if the C API cannot disable telemetry.
    // No Java SDK/telemetry initializer is included in the Android artifact.
    OrtStatus.checkOrtStatus(env.ortApiPtr.ref.DisableTelemetryEvents
        .asFunction<bg.OrtStatusPtr Function(ffi.Pointer<bg.OrtEnv>)>()(env.ptr));
    _session = OrtSession.fromFile(model, OrtSessionOptions());
  }

  late final OrtSession _session;

  @override
  Future<Float32List> embed(Float32List input, int size) async {
    final tensor = OrtValueTensor.createTensorWithDataList(input, [1, 3, size, size]);
    final runOptions = OrtRunOptions();
    try {
      final outputs = await (_session.runAsync(runOptions, {'image': tensor}) ?? Future.value(_session.run(runOptions, {'image': tensor})));
      final value = outputs.first!.value as List;
      final row = (value.first as List).cast<num>();
      for (final o in outputs) {
        o?.release();
      }
      return Float32List.fromList([for (final v in row) v.toDouble()]);
    } finally {
      tensor.release();
      runOptions.release();
    }
  }

  @override
  void dispose() => _session.release();
}

/// Розпізнавач: модель і відбитки з теки ai_model на телефоні.
class AiRecognizer {
  AiRecognizer({required this.manifest, required this.labels, required this.text, required this.embedder, this.gate});

  final AiModelManifest manifest;
  final List<RecognitionLabel> labels;
  final Float32List text;
  final ImageEmbedder embedder;

  /// Критерій «чи є на фото гриб»; `null` — не підходить до цієї моделі, лишається порівняння з «не гриб».
  final MushroomGate? gate;

  @visibleForTesting
  static ImageEmbedder Function(File model) embedderFactory = OrtEmbedder.new;

  /// Відкрити комплект. Склад не сходиться — виняток: краще без розпізнавання, ніж чужі назви видів.
  static Future<AiRecognizer> open(Directory dir, AiModelManifest manifest) async {
    final labels = [
      for (final j in (jsonDecode(await manifest.file(dir, 'labels.json').readAsString()) as List).cast<Map<String, dynamic>>())
        RecognitionLabel.fromJson(j),
    ];
    final text = decodeF16(await manifest.file(dir, 'species_text.f16').readAsBytes());
    if (labels.isEmpty || labels.length != manifest.species || text.length % labels.length != 0) {
      throw StateError('AI model files do not match');
    }
    final gate = await MushroomGate.load();
    return AiRecognizer(
      gate: gate.fits(manifest, text.length ~/ labels.length) ? gate : null,
      manifest: manifest,
      labels: labels,
      text: text,
      embedder: embedderFactory(manifest.file(dir, kEncoderFile)),
    );
  }

  /// Кілька кадрів одного гриба (шапка · ніжка · зріз) → кандидати.
  Future<Recognition> recognize(List<Uint8List> photos) => _oneAtATime(() async {
        final vectors = <Float32List>[];
        for (final p in photos) {
          vectors.add(await _embed(p));
        }
        return _judge(vectors).$2;
      });

  Future<void> _last = Future.value();
  bool _disposed = false;

  /// Розпізнавання — по одному: рушій віддає відповідь усім, хто чекає, тож друге фото отримало б вектор першого.
  Future<T> _oneAtATime<T>(Future<T> Function() work) {
    if (_disposed) return Future.error(StateError('AI model is closed'));
    final done = _last.then((_) => work());
    _last = done.then((_) {}, onError: (_) {});
    return done;
  }

  Future<Float32List> _embed(Uint8List photo) async {
    final m = manifest;
    return embedder.embed(await compute(_prep, (photo, m.imageSize, m.mean, m.std)), m.imageSize);
  }

  /// Одне фото знахідки: чи є на ньому гриб і на які види схоже.
  Future<(PhotoSubject, Recognition)> checkFind(Uint8List photo) =>
      _oneAtATime(() async => _judge([await _embed(photo)]));

  /// Види — лише коли гриб видно впевнено. Кадрів кілька — досить одного з грибом: зріз або ніжка впритул
  /// самі можуть на гриб не скидатися.
  (PhotoSubject, Recognition) _judge(List<Float32List> vectors) {
    const none = Recognition(notMushroom: false, unclear: true, candidates: []);
    final all = rankSpecies(vectors, text, labels, logitScale: manifest.logitScale);
    final g = gate;
    if (g == null) {
      final r = all;
      if (r.notMushroom) return (PhotoSubject.notMushroom, r);
      return (r.unclear ? PhotoSubject.unclear : PhotoSubject.mushroom, r);
    }
    final scores = [for (final v in vectors) g.score(v)];
    if (scores.every((s) => s < g.notBelow)) return (PhotoSubject.notMushroom, const Recognition(notMushroom: true, candidates: []));
    // Кадр, на якому гриба точно немає (рука, листя), не розбавляє впевненість інших кадрів.
    final kept = [for (final (i, v) in vectors.indexed) if (!(scores[i] < g.notBelow)) v];
    var r = kept.length == vectors.length ? all : rankSpecies(kept, text, labels, logitScale: manifest.logitScale);
    // Отруйний вид, який видно лише на одному з кадрів (середнє його приховало) або лише разом із відкинутим,
    // теж лишається: зайве попередження краще за пропущене.
    if (r.candidates.isNotEmpty && r.dangerous == null) {
      Candidate? danger;
      for (final one in [
        all,
        if (kept.length > 1)
          for (final v in kept) rankSpecies([v], text, labels, logitScale: manifest.logitScale),
      ]) {
        final c = one.candidates.where((c) => c.label.poisonous).firstOrNull;
        if (c != null && (danger == null || c.likelihood.index < danger.likelihood.index)) danger = c;
      }
      if (danger != null) r = Recognition(notMushroom: false, candidates: [...r.candidates, danger]);
    }
    // Пошкоджений вектор (NaN) — теж не впевненість: порівняння з ним хибне.
    if (!scores.any((s) => s >= g.sureFrom) || r.candidates.isEmpty) return (PhotoSubject.unclear, none);
    return (PhotoSubject.mushroom, r);
  }

  /// Модель оновили чи видалили: пам'ять звільняємо, коли дораховано вже розпочаті фото, — інакше рушій упаде.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _last.then((_) => embedder.dispose());
  }
}

Float32List _prep((Uint8List, int, List<double>, List<double>) a) => preprocessImage(a.$1, a.$2, a.$3, a.$4);

/// Розпізнавач, коли модель на телефоні; немає — `null`. Відкривається один раз (модель — сотні МБ).
final recognizerProvider = FutureProvider<AiRecognizer?>((ref) async {
  final installed = ref.watch(aiModelProvider.select((s) => s.installed));
  if (installed == null) return null;
  final dir = await AiModelIo.directory();
  if (dir == null) return null;
  AiRecognizer? r;
  var gone = false;
  ref.onDispose(() {
    gone = true;
    r?.dispose();
  });
  if (!await ref.read(aiModelProvider.notifier).proven(installed) || gone) return null;
  r = await AiRecognizer.open(dir, installed);
  if (gone) r.dispose(); // поки відкривали, модель змінилася
  return r;
});

/// Дочекатися розпізнавача. Поки модель відкривається, її можуть вимкнути чи оновити; без слухача провайдер тоді не
/// перерахувався б, і «Розпізнаю…» висіло б без кінця.
final openRecognizerProvider = Provider<Future<AiRecognizer?> Function()>((ref) => () async {
      final alive = ref.listen(recognizerProvider, (_, _) {});
      try {
        return await ref.read(recognizerProvider.future);
      } finally {
        alive.close();
      }
    });
