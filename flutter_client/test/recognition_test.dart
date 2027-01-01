import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_client/core/image_decode.dart';
import 'package:flutter_client/data/local/account_store.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/features/catalog/catalog_detail_screen.dart';
import 'package:flutter_client/features/catalog/catalog_photo.dart';
import 'package:flutter_client/features/catalog/oblast_map.dart';
import 'package:flutter_client/features/recognize/ai_model.dart';
import 'package:flutter_client/features/recognize/capture_screen.dart';
import 'package:flutter_client/features/recognize/mushroom_gate.dart';
import 'package:flutter_client/features/recognize/recognition_flow.dart';
import 'package:flutter_client/features/recognize/recognition_history.dart';
import 'package:flutter_client/features/recognize/recognize_screen.dart';
import 'package:flutter_client/features/recognize/recognizer.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'catalog_article_test.dart' show oblasts;
import 'catalog_test.dart' show catalog;
import 'support/test_fonts.dart';
import 'support/account.dart';

/// Справжнє фото-заглушка (PNG), щоб працювали підготовка й мініатюра.
Uint8List photo({int w = 320, int h = 240, int r = 200, int g = 120, int b = 40}) {
  final im = img.Image(width: w, height: h);
  img.fill(im, color: img.ColorRgb8(r, g, b));
  return Uint8List.fromList(img.encodePng(im));
}

const dim = 4;

/// Класи: білий гриб, бліда поганка (отруйна), лисичка, два «не гриб». Відбитки — одиничні вектори.
final labels = [
  const RecognitionLabel(id: 'boletus_edulis', latin: 'Boletus edulis', name: 'Білий гриб', edibility: 'edible', hasPhoto: true),
  const RecognitionLabel(id: 'amanita_phalloides', latin: 'Amanita phalloides', name: 'Бліда поганка', edibility: 'deadly_poisonous', hasPhoto: true),
  const RecognitionLabel(id: 'cantharellus_cibarius', latin: 'Cantharellus cibarius', name: 'Лисичка справжня', edibility: 'edible', hasPhoto: true),
  const RecognitionLabel(id: 'not_mushroom', latin: '', name: 'Не гриб', edibility: ''),
];
/// Поганка: на осі «не гриб» — нічого.
const _poison = [0.0, 1.0, 0.0, 0.0];

final text = Float32List.fromList([
  1, 0, 0, 0, // білий
  0, 1, 0, 0, // поганка
  0, 0, 1, 0, // лисичка
  0, 0, 0, 1, // не гриб
]);

class FakeEmbedder implements ImageEmbedder {
  FakeEmbedder(List<double> vector) : frames = [vector];
  FakeEmbedder.frames(this.frames);

  /// Вектори кадрів по черзі; останній — для всіх наступних.
  final List<List<double>> frames;
  int calls = 0;

  @override
  Future<Float32List> embed(Float32List input, int size) async {
    return Float32List.fromList(frames[calls++ < frames.length ? calls - 1 : frames.length - 1]);
  }

  @override
  void dispose() {}
}

/// Рушій, який рахує, доки тест не дозволить: видно, скільки фото він має водночас і коли його звільнили.
class SlowEmbedder extends FakeEmbedder {
  SlowEmbedder() : super(const [1, 0, 0, 0]);

  int running = 0, most = 0;
  bool released = false, usedAfterRelease = false;

  @override
  Future<Float32List> embed(Float32List input, int size) async {
    usedAfterRelease |= released;
    most = math.max(most, ++running);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    running--;
    usedAfterRelease |= released;
    return super.embed(input, size);
  }

  @override
  void dispose() => released = true;
}

AiRecognizer recognizer(List<double> vector, {MushroomGate? gate}) => AiRecognizer(
      gate: gate,
      manifest: const AiModelManifest(version: 't', files: [], imageSize: 16, mean: [0.5, 0.5, 0.5], std: [0.5, 0.5, 0.5], species: 3),
      labels: labels,
      text: text,
      embedder: FakeEmbedder(vector),
    );

class FakeCamera implements CaptureCamera {
  int taken = 0;
  bool disposed = false;

  @override
  Future<void> init() async {}

  @override
  Widget preview() => Container(color: Colors.brown);

  @override
  Future<Uint8List> take() async {
    taken++;
    return photo(r: 10 * taken);
  }

  @override
  Future<void> dispose() async => disposed = true;
}

void main() {
  group('Фото знахідки: чи є на ньому гриб', () {
    // Ваги дивляться лише на останню вісь: 1 — гриб, −1 — ні.
    final gate = MushroomGate(model: 'BioCLIP 2', weights: Float32List.fromList([0, 0, 0, -4]), bias: 2, notBelow: -0.5, sureFrom: 0.5);
    Future<(PhotoSubject, Recognition)> check(List<double> v, {MushroomGate? g}) => recognizer(v, gate: g).checkFind(photo());

    test('гриб — види; не гриб і «не впевнений» — без видів', () async {
      final (yes, r) = await check([1, 0, 0, 0], g: gate);
      expect([yes, r.candidates.first.label.id], [PhotoSubject.mushroom, 'boletus_edulis']);
      final (no, n) = await check([0.1, 0, 0, 1], g: gate);
      expect([no, n.notMushroom, n.candidates.isEmpty], [PhotoSubject.notMushroom, true, true]);
      final (unsure, u) = await check([0.87, 0, 0, 0.5], g: gate);
      expect([unsure, u.candidates.isEmpty], [PhotoSubject.unclear, true]);
      expect((await check([double.nan, 0, 0, 0], g: gate)).$1, PhotoSubject.unclear);
    });

    test('кадр без гриба не приглушує інші: отруйний вид лишається попередженням', () async {
      Future<Recognition> recognize(List<List<double>> frames) => AiRecognizer(
            gate: gate,
            manifest: const AiModelManifest(version: 't', files: [], imageSize: 16, mean: [0.5, 0.5, 0.5], std: [0.5, 0.5, 0.5], species: 3),
            labels: labels,
            text: text,
            embedder: FakeEmbedder.frames(frames),
          ).recognize([for (var i = 0; i < frames.length; i++) photo()]);
      final alone = await recognize([_poison]);
      expect(alone.dangerous, isNotNull);
      // Два кадри руки чи листя поруч: раніше середній вектор ставав «не гриб», і попередження зникало.
      final mixed = await recognize([_poison, [0, 0, 0, 1], [0, 0, 0, 1]]);
      expect(mixed.dangerous?.id, alone.dangerous!.id);
      expect(mixed.candidates.first.likelihood, alone.candidates.first.likelihood);
    });

    test('кадри з різними грибами: отруйний на одному з них — попередження, хоч середнє його й приховало', () async {
      // Видів багато, поганка на середньому векторі не потрапляє в перші три.
      final many = [labels[1], for (var i = 0; i < 4; i++) RecognitionLabel(id: 'edible$i', latin: '', name: 'Їстівний $i', edibility: 'edible')];
      List<double> axis(Map<int, double> v) => [for (var d = 0; d < 6; d++) v[d] ?? 0];
      final prints = Float32List.fromList([
        ...axis({0: 1}),
        for (var i = 0; i < 4; i++) ...axis({1: 0.95, 2 + i: 0.3}),
      ]);
      final six = MushroomGate(model: 'BioCLIP 2', weights: Float32List(6), bias: 2, notBelow: -0.5, sureFrom: 0.5);
      Future<Recognition> recognize(List<List<double>> frames) => AiRecognizer(
            gate: six,
            manifest: const AiModelManifest(version: 't', files: [], imageSize: 16, mean: [0.5, 0.5, 0.5], std: [0.5, 0.5, 0.5], species: 5),
            labels: many,
            text: prints,
            embedder: FakeEmbedder.frames(frames),
          ).recognize([for (final _ in frames) photo()]);
      final poison = axis({0: 1}), edible = axis({1: 1});
      final alone = await recognize([poison]);
      expect(alone.dangerous?.id, 'amanita_phalloides');
      expect(rankSpecies([for (final v in [poison, edible, edible]) Float32List.fromList(v)], prints, many).dangerous, isNull, reason: 'умова тесту');
      for (final frames in [[poison, edible, edible], [edible, poison, edible], [edible, edible, poison]]) {
        final r = await recognize(frames);
        expect(r.dangerous?.id, 'amanita_phalloides', reason: '$frames');
        expect(r.candidates.first.label.id, startsWith('edible'), reason: 'порядок решти не змінюється');
      }
      expect((await recognize([edible, edible])).dangerous, isNull, reason: 'без підстав не лякаємо');
    });

    test('«Розпізнати» — той самий критерій, що й для знахідки', () async {
      Future<Recognition> recognize(List<List<double>> frames) =>
          AiRecognizer(
            gate: gate,
            manifest: const AiModelManifest(version: 't', files: [], imageSize: 16, mean: [0.5, 0.5, 0.5], std: [0.5, 0.5, 0.5], species: 3),
            labels: labels,
            text: text,
            embedder: FakeEmbedder.frames(frames),
          ).recognize([for (final _ in frames) photo()]);
      // За назвами найближчий — білий гриб, але критерій гриба не бачить.
      const notMushroom = [0.8, 0.0, 0.0, 0.7];
      expect(rankSpecies([Float32List.fromList(notMushroom)], text, labels).candidates.first.label.id, 'boletus_edulis');
      final no = await recognize([notMushroom]);
      expect([no.notMushroom, no.candidates], [true, isEmpty]);
      final unsure = await recognize([[0.87, 0, 0, 0.5]]);
      expect([unsure.unclear, unsure.candidates], [true, isEmpty]);
      expect((await recognize([[1, 0, 0, 0]])).candidates.first.label.id, 'boletus_edulis');
      // Один кадр із грибом і один без — гриб є; усі без — немає.
      expect((await recognize([notMushroom, [1, 0, 0, 0]])).candidates.first.label.id, 'boletus_edulis');
      expect((await recognize([notMushroom, notMushroom])).notMushroom, isTrue);
      expect((await recognize([[double.nan, 0, 0, 0]])).unclear, isTrue);
    });

    test('модель, до якої ваги не підходять, — порівняння з «не гриб»', () async {
      expect((await check([0, 0, 0, 1])).$1, PhotoSubject.notMushroom);
      expect((await check([1, 0, 0, 0])).$1, PhotoSubject.mushroom);
    });

    test('ваги із застосунку відкриваються й підходять лише до своєї моделі', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final g = await MushroomGate.load();
      AiModelManifest m(String model, {String? sha}) => AiModelManifest(
          version: 't', model: model, files: [AiModelFile(name: kEncoderFile, size: 1, sha256: sha ?? g.encoderSha256)], imageSize: 224, mean: const [], std: const [], species: 1);
      expect(g.fits(m('BioCLIP 2 (imageomics/bioclip-2), MIT'), 768), isTrue);
      expect(g.fits(m('BioCLIP 2'), 512), isFalse);
      expect(g.fits(m('BioCLIP 2', sha: '0' * 64), 768), isFalse, reason: 'та сама назва, але інший файл');
      expect(g.notBelow, lessThan(g.sureFrom));
      expect(g.weights.any((w) => w != 0), isTrue);
    });
  });

  test('Фото рахуються по одному; модель звільняється, коли дораховано розпочаті', () async {
    final e = SlowEmbedder();
    final r = AiRecognizer(
      manifest: const AiModelManifest(version: 't', files: [], imageSize: 16, mean: [0.5, 0.5, 0.5], std: [0.5, 0.5, 0.5], species: 3),
      labels: labels,
      text: text,
      embedder: e,
    );
    final three = r.recognize([photo(), photo(), photo()]);
    final find = r.checkFind(photo());
    r.dispose(); // модель оновили посеред роботи
    expect((await three).candidates, isNotEmpty);
    expect((await find).$1, PhotoSubject.mushroom);
    await Future<void>.delayed(Duration.zero);
    expect([e.calls, e.most, e.usedAfterRelease, e.released], [4, 1, false, true]);
    await expectLater(r.checkFind(photo()), throwsStateError);
  });

  late Directory dir;
  setUpAll(useBundledTestFonts);
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('recognitions');
    RecognitionHistory.directory = () async => dir;
    CatalogPhotoCache.clear();
    CatalogPhotoCache.fetcher = (_) async => null;
    CatalogPhotoCache.directory = () async => null;
  });
  tearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  Future<void> settleFlow(WidgetTester tester, Finder until) async {
    for (var i = 0; i < 400 && until.evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  test('Відбитки float16 → float32', () {
    final b = Uint16List.fromList([0x3C00, 0xC000, 0x3555, 0x0000]).buffer.asUint8List();
    final f = decodeF16(b);
    expect(f[0], 1.0);
    expect(f[1], -2.0);
    expect(f[2], closeTo(0.3333, 1e-3));
    expect(f[3], 0.0);
  });

  test('Підготовка фото: квадрат size×size, NCHW, нормалізація як у моделі', () {
    final x = preprocessImage(photo(w: 300, h: 200, r: 255, g: 0, b: 0), 16, [0.5, 0.5, 0.5], [0.25, 0.25, 0.25]);
    expect(x.length, 3 * 16 * 16);
    expect(x[0], closeTo((1 - 0.5) / 0.25, 1e-3)); // червоний
    expect(x[16 * 16], closeTo((0 - 0.5) / 0.25, 1e-3)); // зелений
  });

  test('Кандидати рівнями без відсотків; отруйний серед схожих — тривога; «не гриб»', () {
    // Найближче до білого, трохи схоже на поганку.
    final r = rankSpecies([Float32List.fromList([0.9, 0.42, 0.1, 0.0])], text, labels);
    expect(r.notMushroom, isFalse);
    expect(r.candidates.first.label.id, 'boletus_edulis');
    expect(r.candidates.first.likelihood, Likelihood.likely);
    expect(r.candidates.map((c) => c.label.id), contains('amanita_phalloides'));
    expect(r.dangerous?.id, 'amanita_phalloides');
    expect(r.candidates.every((c) => !c.label.notMushroom), isTrue);
    // Кілька кадрів — середній вектор.
    final two = rankSpecies([Float32List.fromList([0, 0, 1, 0]), Float32List.fromList([0.2, 0, 0.9, 0])], text, labels);
    expect(two.candidates.first.label.id, 'cantharellus_cibarius');
    final leaf = rankSpecies([Float32List.fromList([0.05, 0, 0.05, 1])], text, labels);
    expect(leaf.notMushroom, isTrue);
    expect(leaf.dangerous, isNull);
  });

  test('Немає впевненості — «не вдалося визначити», а не випадковий вид', () {
    // Однаково схоже на 20 видів: по 5 % на кожен.
    final many = [for (var i = 0; i < 20; i++) RecognitionLabel(id: 's$i', latin: '', name: 'Вид $i', edibility: 'edible')];
    final prints = Float32List.fromList([for (var i = 0; i < 20; i++) ...[1, 0]]);
    final r = rankSpecies([Float32List.fromList([1, 0])], prints, many);
    expect([r.unclear, r.notMushroom, r.candidates.length], [true, false, 0]);
    // Пошкоджений вектор — теж.
    expect(rankSpecies([Float32List.fromList([double.nan, 0])], prints, many).unclear, isTrue);
    // Склад моделі не сходиться — помилка, а не чужі назви.
    expect(() => rankSpecies([Float32List.fromList([1, 0])], prints, many.sublist(1)), throwsStateError);
  });

  test('Комплект моделі: інша кількість назв, ніж у маніфесті, — не відкривається', () async {
    AiRecognizer.embedderFactory = (_) => FakeEmbedder(const [1, 0]);
    addTearDown(() => AiRecognizer.embedderFactory = OrtEmbedder.new);
    AiModelManifest manifest(int species) => AiModelManifest(
          version: 't',
          species: species,
          imageSize: 16,
          mean: const [0, 0, 0],
          std: const [1, 1, 1],
          files: const [
            AiModelFile(name: 'labels.json', size: 1, sha256: 'a'),
            AiModelFile(name: 'species_text.f16', size: 1, sha256: 'b'),
            AiModelFile(name: 'bioclip2_vision_int8.onnx', size: 1, sha256: 'c'),
          ],
        );
    final m = manifest(2);
    m.file(dir, 'labels.json').writeAsStringSync('[{"id":"a"},{"id":"b"}]');
    m.file(dir, 'species_text.f16').writeAsBytesSync(List.filled(8, 0));
    expect((await AiRecognizer.open(dir, m)).labels.length, 2);
    await expectLater(AiRecognizer.open(dir, manifest(3)), throwsStateError);
  });

  testWidgets('«Не вдалося визначити»: без назв видів, із застереженням; в історії — так само', (tester) async {
    const unclear = Recognition(notMushroom: false, unclear: true, candidates: []);
    await tester.pumpWidget(ProviderScope(
      overrides: [accountOwnerProvider.overrideWith(TestOwner.new), catalogProvider.overrideWith((ref) => catalog)],
      child: MaterialApp(home: Scaffold(body: SingleChildScrollView(child: RecognitionResultView(recognition: unclear, photo: MemoryImage(photo()))))),
    ));
    expect(find.text('Не вдалося визначити вид'), findsOneWidget);
    expect(find.textContaining('Не їжте'), findsOneWidget);
    expect(find.text('Схожі гриби'), findsNothing);
    await tester.runAsync(() => const RecognitionHistory(testOwner).add(unclear, photo()));
    final history = await tester.runAsync(const RecognitionHistory(testOwner).load);
    expect(history!.single.recognition.unclear, isTrue);
    await tester.pumpWidget(ProviderScope(
      overrides: [accountOwnerProvider.overrideWith(TestOwner.new), catalogProvider.overrideWith((ref) => catalog)],
      child: const MaterialApp(home: Scaffold(body: RecognitionHistorySheet())),
    ));
    await settleFlow(tester, find.text('Не вдалося визначити'));
    expect(find.text('Не вдалося визначити'), findsOneWidget);
  });

  testWidgets('Thinking photo uses frame-sized decode and stays stable through animation', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(ProviderScope(
      overrides: [catalogProvider.overrideWith((ref) => catalog)],
      child: MaterialApp(home: Scaffold(body: ThinkingView(photo: photo(w: 1280, h: 720)))),
    ));
    await tester.pump(const Duration(milliseconds: 10));
    final finder = find.descendant(of: find.byType(ThinkingView), matching: find.byType(Image)).first;
    final before = tester.widget<Image>(finder);
    final target = coverDecodeWidth(const Size(260, 260), tester.view.devicePixelRatio);
    await tester.pump(const Duration(milliseconds: 100));
    final after = tester.widget<Image>(finder);
    debugPrint('Thinking photo: resize width=${before.image is ResizeImage ? (before.image as ResizeImage).width : "full source"}, reused=${identical(before, after)}');
    expect(before.image, isA<ResizeImage>());
    expect((before.image as ResizeImage).width, target);
    expect(identical(before, after), isTrue);
  });

  testWidgets('Recognition result photos use their displayed dimensions', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    final source = MemoryImage(photo(w: 1280, h: 720));
    final states = [
      (const Recognition(notMushroom: false, unclear: true, candidates: []), 140.0),
      (const Recognition(notMushroom: true, candidates: []), 120.0),
      (Recognition(notMushroom: false, candidates: [Candidate(label: labels.first, likelihood: Likelihood.likely)]), 64.0),
    ];
    for (final (recognition, size) in states) {
      await tester.pumpWidget(ProviderScope(
        overrides: [catalogProvider.overrideWith((ref) => catalog)],
        child: MaterialApp(home: Scaffold(body: SingleChildScrollView(child: RecognitionResultView(recognition: recognition, photo: source)))),
      ));
      final finder = find.descendant(of: find.byType(RecognitionResultView), matching: find.byWidgetPredicate((w) => w is Image && w.width == size && w.height == size));
      final provider = tester.widget<Image>(finder).image;
      debugPrint('Recognition result $size: resize width=${provider is ResizeImage ? provider.width : "full source"}');
      expect(provider, isA<ResizeImage>());
      expect((provider as ResizeImage).width, coverDecodeWidth(Size.square(size), tester.view.devicePixelRatio));
    }
  });

  testWidgets('Знімок у 3 кроки: шапка → ніжка → зріз, галочки, повертає 3 кадри', (tester) async {
    final cam = FakeCamera();
    List<Uint8List>? got;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async => got = await showCapture(context, camera: () => cam),
            child: const Text('go'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.text('Крок 1 з 3 · Шапка'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('capture-shutter')));
    await tester.pumpAndSettle();
    expect(find.text('Крок 2 з 3 · Ніжка'), findsOneWidget);
    expect(find.byKey(const ValueKey('capture-skip')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('capture-shutter')));
    await tester.pumpAndSettle();
    expect(find.text('Крок 3 з 3 · Зріз'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('capture-shutter')));
    await tester.pumpAndSettle();
    expect(got, hasLength(3));
    expect(cam.disposed, isTrue);
  });

  testWidgets('Зріз можна пропустити — повертає зняте', (tester) async {
    List<Uint8List>? got;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(onPressed: () async => got = await showCapture(context, camera: FakeCamera.new), child: const Text('go')),
      ),
    ));
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('capture-shutter')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('capture-skip')));
    await tester.pumpAndSettle();
    expect(got, hasLength(1));
  });

  Widget flow(AiRecognizer r, List<Uint8List> photos) => ProviderScope(
        overrides: [
          accountOwnerProvider.overrideWith(TestOwner.new),
          catalogProvider.overrideWith((ref) => catalog),
          recognizerProvider.overrideWith((ref) => r),
        ],
        child: MaterialApp(home: RecognitionFlowScreen(photos: photos)),
      );

  testWidgets('«ШІ думає» → результат: червона плашка, кандидати рівнями, «Відкрити в довіднику»; записано в історію', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    final r = recognizer([0.9, 0.42, 0.1, 0]);
    await tester.pumpWidget(flow(r, [photo(), photo(), photo()]));
    await tester.pump();
    expect(find.byKey(const ValueKey('flow-thinking')), findsOneWidget);
    expect(find.text('ШІ розглядає гриб…'), findsOneWidget);
    await settleFlow(tester, find.byKey(const ValueKey('result-danger')));
    expect(find.byKey(const ValueKey('result-danger')), findsOneWidget);
    expect(find.textContaining('Серед схожих є отруйний гриб'), findsOneWidget);
    expect(find.text('Найімовірніше'), findsOneWidget);
    expect(find.text('Білий гриб'), findsOneWidget);
    expect(find.byKey(const ValueKey('candidate-open-boletus_edulis')), findsOneWidget);
    expect(find.byKey(const ValueKey('candidate-twins-boletus_edulis')), findsOneWidget);
    expect(find.textContaining('%'), findsNothing); // жодних відсотків
    expect((r.embedder as FakeEmbedder).calls, 3);
    final history = await tester.runAsync(const RecognitionHistory(testOwner).load);
    expect(history, hasLength(1));
    expect(history!.first.recognition.candidates.first.label.id, 'boletus_edulis');
  });

  testWidgets('«Не гриб» — персонаж розводить руками і «Перезняти»', (tester) async {
    await tester.pumpWidget(flow(recognizer([0, 0, 0, 1]), [photo()]));
    await settleFlow(tester, find.byKey(const ValueKey('result-not-mushroom')));
    expect(find.text('Хм… Це не схоже на гриб'), findsOneWidget);
    expect(find.byKey(const ValueKey('result-retake')), findsOneWidget);
  });

  testWidgets('Модель не відкрилась (пам\'ять тощо) — пропозиція знайти в довіднику', (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [catalogProvider.overrideWith((ref) => catalog), recognizerProvider.overrideWith((ref) => null)],
      child: MaterialApp(home: RecognitionFlowScreen(photos: [photo()])),
    ));
    await settleFlow(tester, find.byKey(const ValueKey('flow-error')));
    expect(find.textContaining('знайдіть гриб у довіднику'), findsOneWidget);
  });

  testWidgets('Історія: запис із мініатюрою й найімовірнішим грибом; торкнутися — повний результат', (tester) async {
    await tester.runAsync(() async {
      await const RecognitionHistory(testOwner).add(rankSpecies([Float32List.fromList([0.9, 0.42, 0.1, 0])], text, labels), photo());
    });
    await tester.pumpWidget(ProviderScope(
      overrides: [accountOwnerProvider.overrideWith(TestOwner.new), catalogProvider.overrideWith((ref) => catalog)],
      child: const MaterialApp(home: Scaffold(body: RecognitionHistorySheet())),
    ));
    await settleFlow(tester, find.text('Білий гриб'));
    expect(find.text('Білий гриб'), findsOneWidget);
    expect(find.textContaining('серед схожих отруйний'), findsOneWidget);
    await tester.tap(find.text('Білий гриб'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('result-danger')), findsOneWidget);
  });

  testWidgets('«Як відрізнити» відкриває гриб одразу на розділі двійників', (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [catalogProvider.overrideWith((ref) => catalog), oblastsProvider.overrideWith((ref) => oblasts)],
      child: const MaterialApp(home: CatalogDetailScreen(speciesId: 'boletus_edulis', focus: 'twins')),
    ));
    await tester.pumpAndSettle();
    final twins = find.byKey(const ValueKey('article-twins-section'));
    expect(twins, findsOneWidget);
    final top = tester.getTopLeft(twins).dy;
    expect(top, lessThan(tester.view.physicalSize.height / tester.view.devicePixelRatio)); // на екрані
    expect(top, greaterThanOrEqualTo(0));
  });
}
