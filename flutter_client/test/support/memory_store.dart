import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_client/data/local/local_store.dart';

/// Сховище в пам'яті (без файлів) — для тестів.
class MemoryStore extends LocalStore {
  MemoryStore() : super(Directory.systemTemp);

  final Map<String, Object?> data = {};

  @override
  Future<StoredEntry?> read(String key) async => data.containsKey(key) ? StoredEntry(data: data[key], savedAt: DateTime(2026)) : null;

  /// Диск переповнено.
  bool full = false;

  /// Запис чекає, доки не завершено.
  Completer<void>? gate;

  @override
  Future<void> write(String key, Object? value, {String? etag, DateTime? savedAt}) async {
    if (full) throw const FileSystemException('disk full');
    await gate?.future;
    data[key] = value;
  }

  @override
  Future<void> writeIf(String key, Object? value, {required bool Function() canCommit}) async {
    if (canCommit()) await write(key, value);
  }

  @override
  Future<void> delete(String key) async => data.remove(key);

  @override
  Future<Uint8List?> readBytes(String key) async => null;
}
