import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data' show BytesBuilder;

import 'package:crypto/crypto.dart' show sha256;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import 'package:flutter_client/data/download_bonus.dart';


/// ШІ-розпізнавач (ADR-006): модель BioCLIP 2 (ONNX int8) і відбитки видів лежать у релізі «ai-model»
/// (.github/workflows/ai-model.yml); застосунок завантажує їх на телефон — як офлайн-карту й фото
/// довідника — і далі розпізнає без інтернету.
const kAiModelBase = 'https://github.com/bronukgroup123-huy/desktop-tutorial/releases/download/ai-model';

class AiModelFile {
  const AiModelFile({required this.name, required this.size, required this.sha256});

  final String name;
  final int size;
  final String sha256;

  /// Ім'я на телефоні містить відбиток вмісту: файли різних версій моделі не перезаписують одне
  /// одного, тож перерване оновлення не може змішати модель однієї версії з назвами видів іншої.
  String get storedName => '${sha256.length > 16 ? sha256.substring(0, 16) : sha256}-$name';
}

/// Кодувальник зображень у комплекті моделі.
const kEncoderFile = 'bioclip2_vision_int8.onnx';

/// Маніфест моделі (manifest.json у релізі).
class AiModelManifest {
  const AiModelManifest({
    required this.version,
    required this.files,
    required this.imageSize,
    required this.mean,
    required this.std,
    required this.species,
    this.model = '',
    this.logitScale = 100,
  });

  factory AiModelManifest.fromJson(Map<String, dynamic> j) => AiModelManifest(
        version: j['version'] as String,
        model: (j['model'] as String?) ?? '',
        files: [
          for (final e in (j['files'] as Map<String, dynamic>).entries)
            AiModelFile(
              name: e.key,
              size: ((e.value as Map)['size'] as num).toInt(),
              sha256: (e.value as Map)['sha256'] as String,
            ),
        ],
        imageSize: (j['image_size'] as num?)?.toInt() ?? 224,
        mean: [for (final v in (j['mean'] as List? ?? const [])) (v as num).toDouble()],
        std: [for (final v in (j['std'] as List? ?? const [])) (v as num).toDouble()],
        species: (j['species'] as num?)?.toInt() ?? 0,
        logitScale: (j['logit_scale'] as num?)?.toDouble() ?? 100,
      );

  final String version;

  /// Назва кодувальника зображень («BioCLIP 2 …»).
  final String model;
  final List<AiModelFile> files;
  final int imageSize;
  final List<double> mean, std;
  final int species;

  /// «Температура» схожості (CLIP) — для рівнів кандидатів.
  final double logitScale;

  /// Файл [name] цього комплекту в теці [dir].
  File file(Directory dir, String name) => File('${dir.path}/${files.firstWhere((f) => f.name == name).storedName}');

  int get totalBytes => files.fold(0, (a, f) => a + f.size);
}

/// Доступ до мережі й теки моделі (у тестах підміняється).
class AiModelIo {
  AiModelIo._();

  /// Тека моделі на телефоні (у тестах підміняється).
  static Future<Directory?> Function() directory = () async {
    try {
      return Directory('${(await getApplicationSupportDirectory()).path}/ai_model');
    } catch (_) {
      return null;
    }
  };

  /// Маленький файл цілком (manifest.json); немає мережі / ще немає релізу — `null`.
  @visibleForTesting
  static Future<List<int>?> Function(String url) fetch = _fetch;

  /// Великий файл потоком, з місця [from] (докачування після обриву): кожен шматок — у [onChunk].
  @visibleForTesting
  static Future<bool> Function(String url, int from, Future<void> Function(List<int> chunk) onChunk, bool Function() cancelled)
      stream = _stream;

  static Future<List<int>?> _fetch(String url) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final res = await (await client.getUrl(Uri.parse(url))).close();
      if (res.statusCode != 200) return null;
      final b = BytesBuilder(copy: false);
      await for (final c in res) {
        b.add(c);
      }
      return b.takeBytes();
    } catch (_) {
      return null;
    } finally {
      client.close();
    }
  }

  static Future<bool> _stream(String url, int from, Future<void> Function(List<int>) onChunk, bool Function() cancelled) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      final req = await client.getUrl(Uri.parse(url));
      if (from > 0) req.headers.set(HttpHeaders.rangeHeader, 'bytes=$from-');
      final res = await req.close();
      if (res.statusCode != 200 && res.statusCode != 206) return false;
      // Сервер не докачує (200 замість 206) і шле файл із початку — уже завантажене пропускаємо.
      var skip = res.statusCode == 200 ? from : 0;
      await for (final c in res) {
        if (cancelled()) return false;
        if (skip >= c.length) {
          skip -= c.length;
          continue;
        }
        await onChunk(skip == 0 ? c : c.sublist(skip));
        skip = 0;
      }
      return true;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }
}

/// Стан ШІ-розпізнавача на телефоні.
class AiModelState {
  const AiModelState({
    this.checked = false,
    this.installed,
    this.remote,
    this.downloading = false,
    this.bytesDone = 0,
    this.bytesTotal = 0,
    this.error,
  });

  final bool checked;

  /// Встановлена (перевірена sha256) версія; `null` — моделі на телефоні немає.
  final AiModelManifest? installed;

  /// Що лежить у релізі; `null` — без мережі або моделі ще немає.
  final AiModelManifest? remote;
  final bool downloading;
  final int bytesDone, bytesTotal;
  final String? error;

  bool get ready => installed != null;
  bool get updateAvailable => installed != null && remote != null && remote!.version != installed!.version;

  AiModelState copyWith({
    bool? checked,
    AiModelManifest? installed,
    bool clearInstalled = false,
    AiModelManifest? remote,
    bool? downloading,
    int? bytesDone,
    int? bytesTotal,
    String? error,
    bool clearError = false,
  }) =>
      AiModelState(
        checked: checked ?? this.checked,
        installed: clearInstalled ? null : (installed ?? this.installed),
        remote: remote ?? this.remote,
        downloading: downloading ?? this.downloading,
        bytesDone: bytesDone ?? this.bytesDone,
        bytesTotal: bytesTotal ?? this.bytesTotal,
        error: clearError ? null : (error ?? this.error),
      );
}

Future<String> _sha256Of(String path) => Isolate.run(() async => (await sha256.bind(File(path).openRead()).first).toString());

class AiModelController extends Notifier<AiModelState> {
  bool _cancel = false;

  @override
  AiModelState build() {
    Future.microtask(refresh);
    return const AiModelState();
  }

  Future<AiModelManifest?>? _checking;

  /// Що встановлено й перевірено. Кілька запитів одразу чекають на одну перевірку: хеш моделі рахуємо раз.
  Future<AiModelManifest?> _local() => _checking ??= _readLocal().whenComplete(() => _checking = null);

  Future<AiModelManifest?> _readLocal() async {
    final dir = await AiModelIo.directory();
    final f = dir == null ? null : File('${dir.path}/manifest.json');
    if (f == null || !await f.exists()) return null;
    try {
      final m = AiModelManifest.fromJson(jsonDecode(await f.readAsString()) as Map<String, dynamic>);
      for (final file in m.files) {
        if (!await _verified(dir!, file) && !await _adoptLegacy(dir, file)) return null;
      }
      return m;
    } catch (_) {
      return null;
    }
  }

  /// Файл на місці й саме той. Для напису «модель готова» досить позначки про попередню перевірку (розмір і час зміни
  /// файлу ті самі); перед самим розпізнаванням вміст звіряє [proven].
  Future<bool> _verified(Directory dir, AiModelFile f, {bool again = false}) async {
    final path = '${dir.path}/${f.storedName}';
    final stat = await File(path).stat();
    if (stat.type != FileSystemEntityType.file || stat.size != f.size) return false;
    final at = stat.modified.microsecondsSinceEpoch;
    if (!again && (await _marks(dir))[f.storedName] == at) return true;
    if (await _sha256Of(path) != f.sha256) return false;
    _hashed[path] = at;
    await _mark(dir, f, at);
    return true;
  }

  /// Файли, чий sha256 пораховано після запуску застосунку, і час їхньої зміни тоді.
  static final _hashed = <String, int>{};

  /// «Застосунок запущено знову» (тести).
  @visibleForTesting
  static void forgetHashed() => _hashed.clear();

  (AiModelManifest, Future<bool>)? _proving;

  /// Вміст усіх файлів комплекту — саме той, що в маніфесті: sha256 рахується один раз після кожного запуску, до
  /// першого розпізнавання. Час зміни файлу не доводить, що файл цілий, а від моделі залежить, чи впізнає вона отруйний
  /// гриб. Ні — модель вимикається, і її можна завантажити знову.
  Future<bool> proven(AiModelManifest m) {
    final now = _proving;
    if (now != null && identical(now.$1, m)) return now.$2;
    late final Future<bool> job;
    job = _prove(m).whenComplete(() {
      if (identical(_proving?.$2, job)) _proving = null;
    });
    _proving = (m, job);
    return job;
  }

  Future<bool> _prove(AiModelManifest m) async {
    var good = false;
    try {
      final dir = await AiModelIo.directory();
      if (dir == null) return false;
      good = true;
      for (final f in m.files) {
        final path = '${dir.path}/${f.storedName}';
        final stat = await File(path).stat();
        if (stat.size == f.size && _hashed[path] == stat.modified.microsecondsSinceEpoch) continue;
        if (!await _verified(dir, f, again: true)) {
          good = false;
          break;
        }
      }
      // Без позначок наступна перевірка теж порахує хеш, а не повірить часу зміни.
      if (!good && await _marksFile(dir).exists()) await _marksFile(dir).delete();
    } catch (_) {
      good = false;
    }
    if (!good && state.installed?.version == m.version) {
      state = state.copyWith(clearInstalled: true, error: 'Файл моделі на телефоні пошкоджено — завантажте її ще раз.');
    }
    return good;
  }

  /// Порахувати хеш заздалегідь, поки людина наводить камеру.
  Future<void> warmUp() async {
    try {
      final m = state.installed ?? await _local();
      if (m != null) await proven(m);
    } catch (_) {}
  }

  static File _marksFile(Directory dir) => File('${dir.path}/verified.json');

  Future<Map<String, dynamic>> _marks(Directory dir) async {
    try {
      return jsonDecode(await _marksFile(dir).readAsString()) as Map<String, dynamic>;
    } catch (_) {
      return {};
    }
  }

  /// Не записалося — не біда: наступного запуску перевіримо ще раз.
  Future<void> _mark(Directory dir, AiModelFile f, int at) async {
    try {
      await _marksFile(dir).writeAsString(jsonEncode({...await _marks(dir), f.storedName: at}), flush: true);
    } catch (_) {}
  }

  /// Файл зі старої версії застосунку лежить під звичайним ім'ям і міг лишитися від перерваного
  /// оновлення — один раз звіряємо sha256 і лише тоді беремо.
  Future<bool> _adoptLegacy(Directory dir, AiModelFile f) async {
    final old = File('${dir.path}/${f.name}');
    final stored = File('${dir.path}/${f.storedName}');
    try {
      if (await old.exists() && await old.length() == f.size && await _sha256Of(old.path) == f.sha256) {
        await old.rename(stored.path);
        await _mark(dir, f, (await stored.stat()).modified.microsecondsSinceEpoch);
        return true;
      }
    } on FileSystemException {
      // нижче
    }
    // Перевірка після запуску й «Завантажити» могли збігтися в часі: файл уже перейменовано.
    return _verified(dir, f);
  }

  /// Прибрати файли інших версій. Не вийшло — не біда: спробуємо після наступного завантаження.
  Future<void> _clean(Directory dir, AiModelManifest keep) async {
    final names = {'manifest.json', 'verified.json', for (final f in keep.files) f.storedName};
    try {
      await for (final e in dir.list()) {
        if (e is File && !names.contains(e.uri.pathSegments.last)) await e.delete();
      }
    } catch (_) {}
  }

  Future<AiModelManifest?> _remote() async {
    final raw = await AiModelIo.fetch('$kAiModelBase/manifest.json');
    if (raw == null) return null;
    try {
      return AiModelManifest.fromJson(jsonDecode(utf8.decode(raw)) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  Future<void> refresh() async {
    try {
      final local = await _local();
      state = state.copyWith(checked: true, installed: local, clearInstalled: local == null);
      // Модель на телефоні — +10 спор за ШІ-розпізнавач (раз на акаунт; і для завантаженої раніше).
      if (local != null) unawaited(ref.read(downloadBonusProvider.notifier).report(DownloadItem.aiModel));
      final remote = await _remote();
      if (remote != null) state = state.copyWith(remote: remote);
    } catch (_) {
      state = state.copyWith(checked: true);
    }
  }

  /// Завантажити (або оновити) модель: докачування після обриву, перевірка sha256 кожного файлу.
  /// Комплект вмикається одним кроком — записом маніфесту, коли всі файли на місці й перевірені;
  /// до того працює попередня версія.
  Future<void> start() async {
    if (state.downloading) return;
    state = state.copyWith(downloading: true, clearError: true);
    try {
      await _download();
    } catch (_) {
      state = state.copyWith(error: 'Не вдалося зберегти модель — перевірте, чи є вільне місце на телефоні.');
    }
    await _checking; // перевірка, що почалась раніше, нових файлів могла не бачити
    state = state.copyWith(downloading: false);
    await refresh();
  }

  Future<void> _download() async {
    _cancel = false;
    // Маніфест беремо свіжий: реліз міг оновитися, поки застосунок відкритий.
    final remote = await _remote() ?? state.remote;
    final dir = await AiModelIo.directory();
    if (remote == null || dir == null) {
      state = state.copyWith(error: 'Не вдалося отримати модель — перевірте інтернет.');
      return;
    }
    await dir.create(recursive: true);
    // Що вже є (і правильне) — не качаємо вдруге.
    final todo = <AiModelFile>[];
    var done = 0;
    for (final f in remote.files) {
      final p = File('${dir.path}/${f.storedName}');
      var good = false;
      if (await p.exists()) {
        good = await _verified(dir, f, again: true);
        if (!good) await p.delete();
      }
      if (good || await _adoptLegacy(dir, f)) {
        done += f.size;
      } else {
        todo.add(f);
      }
    }
    state = state.copyWith(remote: remote, bytesDone: done, bytesTotal: remote.totalBytes);
    String? error;
    for (final f in todo) {
      final part = File('${dir.path}/${f.storedName}.part');
      var have = await part.exists() ? await part.length() : 0;
      if (have > f.size) {
        await part.delete();
        have = 0;
      }
      done += have;
      final sink = part.openWrite(mode: FileMode.append);
      var ok = false;
      try {
        ok = have == f.size ||
            await AiModelIo.stream('$kAiModelBase/${f.name}', have, (chunk) async {
              sink.add(chunk);
              done += chunk.length;
              state = state.copyWith(bytesDone: done);
            }, () => _cancel);
      } finally {
        await sink.close();
      }
      if (_cancel) break;
      if (!ok) {
        error = 'Завантаження перервалось — натисніть «Продовжити», докачається з того ж місця.';
        break;
      }
      if (await part.length() != f.size || await _sha256Of(part.path) != f.sha256) {
        await part.delete(); // пошкоджений — наступного разу заново
        error = 'Файл моделі пошкоджено під час завантаження — спробуйте ще раз.';
        break;
      }
      final file = await part.rename('${dir.path}/${f.storedName}');
      final at = (await file.stat()).modified.microsecondsSinceEpoch;
      _hashed[file.path] = at;
      await _mark(dir, f, at);
    }
    if (!_cancel && error == null) {
      final next = File('${dir.path}/manifest.json.next');
      await next.writeAsString(jsonEncode(_manifestJson(remote)), flush: true);
      await next.rename('${dir.path}/manifest.json');
      await _clean(dir, remote);
    }
    if (error != null) state = state.copyWith(error: error);
  }

  void stop() => _cancel = true;

  Future<void> deleteModel() async {
    _cancel = true;
    final dir = await AiModelIo.directory();
    if (dir != null && await dir.exists()) await dir.delete(recursive: true);
    state = state.copyWith(clearInstalled: true, downloading: false, bytesDone: 0, clearError: true);
  }

  static Map<String, dynamic> _manifestJson(AiModelManifest m) => {
        'version': m.version,
        'model': m.model,
        'image_size': m.imageSize,
        'mean': m.mean,
        'std': m.std,
        'species': m.species,
        'logit_scale': m.logitScale,
        'files': {for (final f in m.files) f.name: {'size': f.size, 'sha256': f.sha256}},
      };
}

final aiModelProvider = NotifierProvider<AiModelController, AiModelState>(AiModelController.new);
