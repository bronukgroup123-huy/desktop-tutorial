import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' show sha256;
import 'package:flutter/material.dart';
import 'package:flutter_client/features/recognize/ai_model.dart';
import 'package:flutter_client/features/recognize/mushroom_gate.dart';
import 'package:flutter_client/features/recognize/recognize_banner.dart';
import 'package:flutter_client/features/recognize/recognizer.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Реліз «ai-model» у пам'яті: файли й маніфест; [cutAt] — обрив передачі після стількох байтів.
class FakeRelease {
  FakeRelease({this.version = '2026.11.17'});

  final String version;
  final files = {
    'bioclip2_vision_int8.onnx': List<int>.generate(5000, (i) => i % 251),
    'species_text.f16': List<int>.generate(1200, (i) => (i * 7) % 256),
    'labels.json': utf8.encode('[{"id":"boletus_edulis"}]'),
  };
  int? cutAt;
  final starts = <String, int>{};
  bool corrupt = false;

  Map<String, dynamic> manifest() => {
        'version': version,
        'model': 'BioCLIP 2 (imageomics/bioclip-2), MIT',
        'image_size': 224,
        'mean': [0.48, 0.45, 0.4],
        'std': [0.26, 0.26, 0.27],
        'species': 326,
        'files': {for (final e in files.entries) e.key: {'size': e.value.length, 'sha256': sha256.convert(e.value).toString()}},
      };

  void install() {
    AiModelIo.fetch = (url) async => url.endsWith('manifest.json') ? utf8.encode(jsonEncode(manifest())) : null;
    AiModelIo.stream = (url, from, onChunk, cancelled) async {
      final name = url.split('/').last;
      starts[name] = from;
      var data = files[name]!;
      if (corrupt) data = [...data]..[data.length - 1] ^= 0xff;
      var sent = from;
      while (sent < data.length) {
        if (cutAt != null && sent >= cutAt!) return false;
        final end = (sent + 700).clamp(0, data.length);
        await onChunk(data.sublist(sent, end));
        sent = end;
      }
      return true;
    };
  }
}

void main() {
  late Directory dir;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('ai_model');
    AiModelIo.directory = () async => dir;
  });
  tearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  ProviderContainer container() {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    return c;
  }

  test('Модель із релізу: розмір з маніфесту → завантаження → перевірено sha256 → готова', () async {
    final r = FakeRelease()..install();
    final c = container();
    final ctrl = c.read(aiModelProvider.notifier);
    await ctrl.refresh();
    var s = c.read(aiModelProvider);
    expect(s.ready, isFalse);
    expect(s.remote!.totalBytes, 5000 + 1200 + r.files['labels.json']!.length);
    await ctrl.start();
    s = c.read(aiModelProvider);
    expect(s.ready, isTrue);
    expect(s.installed!.version, '2026.11.17');
    expect(s.installed!.file(dir, 'bioclip2_vision_int8.onnx').lengthSync(), 5000);
    // Нове відкриття застосунку — модель на місці, без мережі.
    AiModelIo.fetch = (_) async => null;
    final c2 = container();
    await c2.read(aiModelProvider.notifier).refresh();
    expect(c2.read(aiModelProvider).ready, isTrue);
  });

  test('Перевірка «чи є на фото гриб» працює і після збереження моделі на телефон', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final gate = await MushroomGate.load();
    FakeRelease().install();
    final c = container();
    await c.read(aiModelProvider.notifier).start();
    // Назва та сама, а файл кодувальника інший — ваги перевірки до нього не підходять.
    expect(c.read(aiModelProvider).installed!.model, startsWith(gate.model));
    expect(gate.fits(c.read(aiModelProvider).installed!, 768), isFalse);
    AiModelManifest saved(String sha) => AiModelManifest.fromJson({
          'version': 'old',
          'files': {'bioclip2_vision_int8.onnx': {'size': 1, 'sha256': sha}},
        });
    expect(gate.fits(saved(gate.encoderSha256), 768), isTrue);
    expect(gate.fits(saved('0' * 64), 768), isFalse);
    // Той самий хеш в іншого файлу комплекту — не доказ: вектори рахує кодувальник.
    expect(
        gate.fits(
            AiModelManifest.fromJson({
              'version': 'mixed',
              'files': {
                'bioclip2_vision_int8.onnx': {'size': 1, 'sha256': '0' * 64},
                'species_text.f16': {'size': 1, 'sha256': gate.encoderSha256},
              },
            }),
            768),
        isFalse);
  });

  test('Файл зіпсувався на телефоні (розмір той самий) — модель не вмикається, «Завантажити» лагодить', () async {
    final r = FakeRelease()..install();
    final c = container();
    await c.read(aiModelProvider.notifier).start();
    final model = c.read(aiModelProvider).installed!.file(dir, 'bioclip2_vision_int8.onnx');
    model.writeAsBytesSync([...r.files['bioclip2_vision_int8.onnx']!]..[17] ^= 0xff);
    model.setLastModifiedSync(DateTime(2030));

    final c2 = container();
    await c2.read(aiModelProvider.notifier).refresh();
    expect(c2.read(aiModelProvider).ready, isFalse);
    await c2.read(aiModelProvider.notifier).start();
    expect(c2.read(aiModelProvider).ready, isTrue);
    expect(model.readAsBytesSync(), r.files['bioclip2_vision_int8.onnx']);
  });

  test('Зіпсувався вміст, а розмір і час зміни ті самі — перед розпізнаванням модель вимикається', () async {
    final r = FakeRelease()..install();
    await container().read(aiModelProvider.notifier).start();
    final file = dir.listSync().whereType<File>().firstWhere((f) => f.path.endsWith('species_text.f16'));
    final before = file.lastModifiedSync();
    file
      ..writeAsBytesSync([...r.files['species_text.f16']!]..[3] ^= 0xff)
      ..setLastModifiedSync(before);
    AiModelController.forgetHashed(); // новий запуск застосунку
    AiModelIo.fetch = (_) async => null;

    final c = container();
    final ctrl = c.read(aiModelProvider.notifier);
    await ctrl.refresh();
    expect(c.read(aiModelProvider).ready, isTrue, reason: 'швидка перевірка вмісту не читає');
    expect(await c.read(openRecognizerProvider)().timeout(const Duration(seconds: 5)), isNull);
    expect([c.read(aiModelProvider).ready, c.read(aiModelProvider).error], [false, contains('пошкоджено')]);
    // і після ще одного запуску позначка не обманює
    final c2 = container();
    await c2.read(aiModelProvider.notifier).refresh();
    expect(c2.read(aiModelProvider).ready, isFalse);
  });

  test('Справна модель: хеш — один раз після запуску; одночасні запити чекають на одну перевірку', () async {
    FakeRelease().install();
    await container().read(aiModelProvider.notifier).start();
    AiModelController.forgetHashed();
    final c = container();
    final ctrl = c.read(aiModelProvider.notifier);
    await ctrl.refresh();
    final m = c.read(aiModelProvider).installed!;
    final first = ctrl.proven(m);
    expect(identical(first, ctrl.proven(m)), isTrue);
    expect(await first, isTrue);
    expect([await ctrl.proven(m), c.read(aiModelProvider).ready], [true, true]);
  });

  test('Позначок перевірки немає (попередня версія застосунку) — хеш рахується один раз', () async {
    final r = FakeRelease()..install();
    await container().read(aiModelProvider.notifier).start();
    final marks = File('${dir.path}/verified.json');
    marks.deleteSync();
    final model = File('${dir.path}/${dir.listSync().map((f) => f.uri.pathSegments.last).firstWhere((n) => n.endsWith('species_text.f16'))}');
    final c = container();
    await c.read(aiModelProvider.notifier).refresh();
    expect(c.read(aiModelProvider).ready, isTrue);
    expect(marks.existsSync(), isTrue);

    marks.deleteSync();
    final at = model.lastModifiedSync();
    model.writeAsBytesSync([...r.files['species_text.f16']!]..[3] ^= 0xff);
    model.setLastModifiedSync(at);
    final bad = container();
    await bad.read(aiModelProvider.notifier).refresh();
    expect(bad.read(aiModelProvider).ready, isFalse);
  });

  test('Обрив — «Продовжити» докачує з того ж місця (Range), не з нуля', () async {
    final r = FakeRelease()
      ..cutAt = 2100
      ..install();
    final c = container();
    final ctrl = c.read(aiModelProvider.notifier);
    await ctrl.start();
    expect(c.read(aiModelProvider).ready, isFalse);
    expect(c.read(aiModelProvider).error, isNotNull);
    r.cutAt = null;
    await ctrl.start();
    expect(c.read(aiModelProvider).ready, isTrue);
    expect(r.starts['bioclip2_vision_int8.onnx'], 2100);
  });

  test('Пошкоджений файл (sha256) — не встановлюється', () async {
    FakeRelease()
      ..corrupt = true
      ..install();
    final c = container();
    await c.read(aiModelProvider.notifier).start();
    expect(c.read(aiModelProvider).ready, isFalse);
    expect(c.read(aiModelProvider).error, contains('пошкоджено'));
  });

  test('Файл на телефоні зіпсувався, довжина та сама: «Завантажити» замінює його, без мережі — моделі немає', () async {
    final r = FakeRelease()..install();
    final c = container();
    final ctrl = c.read(aiModelProvider.notifier);
    await ctrl.start();
    final file = c.read(aiModelProvider).installed!.file(dir, 'bioclip2_vision_int8.onnx');
    final good = r.files['bioclip2_vision_int8.onnx']!;

    file.writeAsBytesSync([...good]..[10] ^= 0xff);
    r.cutAt = 0; // мережа обірвалась
    await ctrl.start();
    expect(c.read(aiModelProvider).ready, isFalse, reason: 'зіпсованому файлу не віримо');
    final c2 = container();
    await c2.read(aiModelProvider.notifier).refresh();
    expect(c2.read(aiModelProvider).ready, isFalse, reason: 'і після перезапуску');

    r.cutAt = null;
    await ctrl.start();
    expect(c.read(aiModelProvider).ready, isTrue);
    expect(c.read(aiModelProvider).installed!.file(dir, 'bioclip2_vision_int8.onnx').readAsBytesSync(), good);
  });

  /// Нова версія: та сама модель, інші назви видів і відбитки (того ж розміру).
  FakeRelease nextRelease() => FakeRelease(version: '2026.12.01')
    ..files['species_text.f16'] = List<int>.generate(1200, (i) => (i * 11) % 256)
    ..files['labels.json'] = utf8.encode('[{"id":"amanita_verna01"}]');

  String labelsOf(AiModelManifest m) => m.file(dir, 'labels.json').readAsStringSync();

  /// Так файли клала попередня версія застосунку — під звичайними іменами.
  void legacyInstall(Map<String, List<int>> files, Map<String, dynamic> manifest) {
    for (final e in files.entries) {
      File('${dir.path}/${e.key}').writeAsBytesSync(e.value);
    }
    File('${dir.path}/manifest.json').writeAsStringSync(jsonEncode(manifest));
  }

  test('Оновлення перервалось після частини файлів — працює попередня версія цілком; потім — нова', () async {
    FakeRelease().install();
    final c = container();
    final ctrl = c.read(aiModelProvider.notifier);
    await ctrl.start();

    final next = nextRelease()..install();
    final full = AiModelIo.stream;
    // Відбитки вже завантажились, назви видів — ні.
    AiModelIo.stream = (url, from, onChunk, cancelled) => url.endsWith('labels.json') ? Future.value(false) : full(url, from, onChunk, cancelled);
    await ctrl.start();
    expect(c.read(aiModelProvider).error, contains('Продовжити'));

    final c2 = container();
    await c2.read(aiModelProvider.notifier).refresh();
    var m = c2.read(aiModelProvider).installed!;
    expect(m.version, '2026.11.17');
    expect(labelsOf(m), contains('boletus_edulis'));
    expect(m.file(dir, 'species_text.f16').readAsBytesSync(), FakeRelease().files['species_text.f16']);

    AiModelIo.stream = full;
    await c2.read(aiModelProvider.notifier).start();
    m = c2.read(aiModelProvider).installed!;
    expect(m.version, '2026.12.01');
    expect(labelsOf(m), contains('amanita_verna01'));
    expect(next.starts.containsKey('bioclip2_vision_int8.onnx'), isFalse, reason: 'незмінену модель не качаємо вдруге');
    expect(dir.listSync().length, 5, reason: 'старі файли прибрано; маніфест і позначки перевірки — лишаються');
  });

  test('Модель від попередньої версії застосунку: справна — без нового завантаження, змішана — не вмикається', () async {
    final r = FakeRelease()..install();
    legacyInstall(r.files, r.manifest());
    final c = container();
    await c.read(aiModelProvider.notifier).refresh();
    expect(c.read(aiModelProvider).ready, isTrue);
    expect(r.starts, isEmpty);

    // Перевірка після запуску й «Завантажити» одночасно — без помилки.
    dir.listSync().forEach((f) => f.deleteSync());
    legacyInstall(r.files, r.manifest());
    final both = container();
    final ctrl = both.read(aiModelProvider.notifier);
    await Future.wait([ctrl.refresh(), ctrl.start()]);
    expect(both.read(aiModelProvider).error, isNull);
    expect(both.read(aiModelProvider).ready, isTrue);
    expect(r.starts, isEmpty);

    dir.listSync().forEach((f) => f.deleteSync());
    // Старий маніфест, але відбитки вже від нової версії — розмір той самий.
    legacyInstall({...r.files, 'species_text.f16': nextRelease().files['species_text.f16']!}, r.manifest());
    final c2 = container();
    await c2.read(aiModelProvider.notifier).refresh();
    expect(c2.read(aiModelProvider).ready, isFalse);
    await c2.read(aiModelProvider.notifier).start();
    expect(c2.read(aiModelProvider).ready, isTrue);
    expect(r.starts.keys, isNot(contains('bioclip2_vision_int8.onnx')));
  });

  test('Немає місця під час запису — пояснення, попередня версія працює, можна спробувати ще раз', () async {
    FakeRelease().install();
    final c = container();
    final ctrl = c.read(aiModelProvider.notifier);
    await ctrl.start();
    nextRelease().install();
    final full = AiModelIo.stream;
    AiModelIo.stream = (_, _, _, _) async => throw const FileSystemException('No space left on device');
    await ctrl.start();
    final s = c.read(aiModelProvider);
    expect(s.downloading, isFalse);
    expect(s.error, contains('вільне місце'));
    expect(s.installed!.version, '2026.11.17');
    AiModelIo.stream = full;
    await ctrl.start();
    expect(c.read(aiModelProvider).installed!.version, '2026.12.01');
  });

  test('Нова версія в релізі — «Оновити»; «Видалити» звільняє місце', () async {
    FakeRelease().install();
    final c = container();
    final ctrl = c.read(aiModelProvider.notifier);
    await ctrl.start();
    FakeRelease(version: '2026.12.01').install();
    await ctrl.refresh();
    expect(c.read(aiModelProvider).updateAvailable, isTrue);
    await ctrl.deleteModel();
    expect(c.read(aiModelProvider).ready, isFalse);
    expect(dir.existsSync(), isFalse);
  });

  testWidgets('Банер: «Завантажити ШІ · розмір» → «Зробити 3 фото» → меню «Видалити»', (tester) async {
    FakeRelease().install();
    await tester.pumpWidget(const ProviderScope(child: MaterialApp(home: Scaffold(body: SingleChildScrollView(child: RecognizeBanner())))));
    Future<void> until(Finder f) async {
      for (var i = 0; i < 2000 && f.evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
        await tester.pump();
      }
    }

    await until(find.byKey(const ValueKey('ai-download')));
    expect(find.textContaining('Завантажити ШІ'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ai-download')));
    await until(find.byKey(const ValueKey('ai-ready')));
    expect(find.text('Зробити 3 фото'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ai-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ai-delete')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ai-delete-confirm')));
    await until(find.byKey(const ValueKey('ai-download')));
    expect(find.byKey(const ValueKey('ai-download')), findsOneWidget);
  });
}
