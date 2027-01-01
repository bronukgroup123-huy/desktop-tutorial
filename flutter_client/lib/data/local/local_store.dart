import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_client/core/app_clock.dart';

/// Запис у локальному сховищі: дані + коли збережено + ETag сервера.
class StoredEntry {
  const StoredEntry({required this.data, required this.savedAt, this.etag});

  final Object? data;
  final DateTime savedAt;
  final String? etag;
}

/// Просте файлове сховище JSON на телефоні (офлайн-режим).
///
/// Один ключ — один файл `<dir>/<key>.json`. Використовується для лісів і кордону
/// області (завантажуються один раз) та останніх прогнозів.
class LocalStore {
  LocalStore(this.dir);

  final Directory dir;

  static final _safeKey = RegExp(r'^[a-z0-9_.:-]+$');

  File _file(String key, [String ext = 'json']) {
    if (!_safeKey.hasMatch(key)) throw ArgumentError.value(key, 'key');
    return File('${dir.path}/$key.$ext');
  }

  static const _exts = ['.json', '.bin'];

  /// Ключ із назви файлу (`null` — чужий файл, напр. `.tmp`).
  static String? _keyOf(String name) {
    for (final ext in _exts) {
      if (name.endsWith(ext)) return name.substring(0, name.length - ext.length);
    }
    return null;
  }

  /// Двійкові дані (файл лісів області, gzip) — без JSON-обгортки.
  Future<Uint8List?> readBytes(String key) async {
    final f = _file(key, 'bin');
    return await f.exists() ? f.readAsBytes() : null;
  }

  Future<void> writeBytes(String key, List<int> bytes) async {
    await dir.create(recursive: true);
    final tmp = File('${_file(key, 'bin').path}.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(_file(key, 'bin').path);
  }

  Future<StoredEntry?> read(String key) async {
    final f = _file(key);
    if (!await f.exists()) return null;
    try {
      final json = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      return StoredEntry(
        data: json['data'],
        savedAt: DateTime.parse(json['saved_at'] as String),
        etag: json['etag'] as String?,
      );
    } catch (_) {
      await f.delete(); // пошкоджений файл — просто перезавантажимо
      return null;
    }
  }

  Future<void> write(String key, Object? data, {String? etag, DateTime? savedAt}) async {
    await dir.create(recursive: true);
    final tmp = File('${_file(key).path}.tmp');
    await tmp.writeAsString(jsonEncode({
      'saved_at': (savedAt ?? clock.now()).toIso8601String(),
      'etag': etag,
      'data': data,
    }));
    await tmp.rename(_file(key).path); // атомарний запис
  }

  /// Stage a JSON write, then atomically publish only if its owner is still current.
  Future<void> writeIf(String key, Object? data, {required bool Function() canCommit}) async {
    final file = _file(key);
    await dir.create(recursive: true);
    if (!canCommit()) return;
    final stage = await dir.createTemp('.offline_stage_');
    try {
      if (!canCommit()) return;
      final tmp = File('${stage.path}/entry.json');
      await tmp.writeAsString(jsonEncode({
        'saved_at': clock.now().toIso8601String(),
        'data': data,
      }), flush: true);
      // No async gap between the ownership check and the atomic rename.
      if (canCommit()) tmp.renameSync(file.path);
    } finally {
      await stage.delete(recursive: true);
    }
  }

  Future<bool> has(String key) => _file(key).exists();

  /// Перейменовує запис — одна дія файлової системи: або старий ключ, або новий, і місця на диску не треба.
  Future<void> move(String from, String to) async => _file(from).rename(_file(to).path);

  Future<void> delete(String key) async {
    for (final f in [_file(key), _file(key, 'bin')]) {
      if (await f.exists()) await f.delete();
    }
  }

  /// Видаляє всі ключі з префіксом, крім [except] (стара область після зміни Home Region).
  /// [keepPrefix] — не видаляти ключі, що починаються з нього (плитки поточної області).
  Future<void> deleteByPrefix(String prefix, {String? except, String? keepPrefix}) =>
      deleteByPrefixRetaining(prefix, except: except, keepPrefix: keepPrefix);

  /// Retain files/keys for both selected regions, without modifying unrelated cache callers.
  Future<void> deleteByPrefixRetaining(String prefix, {String? except, String? keepPrefix, Set<String> keepKeys = const {}, Set<String> keepPrefixes = const {}}) async {
    if (!await dir.exists()) return;
    await for (final e in dir.list()) {
      final key = _keyOf(e.uri.pathSegments.last);
      if (e is File &&
          key != null &&
          key.startsWith(prefix) &&
          key != except &&
          !keepKeys.contains(key) &&
          !keepPrefixes.any(key.startsWith) &&
          (keepPrefix == null || !key.startsWith(keepPrefix))) {
        await e.delete();
      }
    }
  }

  /// Видаляє ключі з префіксом, збережені раніше за [maxAge] (старі прогнози).
  Future<void> pruneOlderThan(String prefix, Duration maxAge, {DateTime? now}) async {
    if (!await dir.exists()) return;
    final limit = (now ?? clock.now()).subtract(maxAge);
    await for (final e in dir.list()) {
      final name = e.uri.pathSegments.last;
      if (e is File && name.startsWith(prefix) && name.endsWith('.json')) {
        if ((await e.lastModified()).isBefore(limit)) await e.delete();
      }
    }
  }
}
