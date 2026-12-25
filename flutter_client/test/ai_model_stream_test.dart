import 'dart:io';

import 'package:flutter_client/features/recognize/ai_model.dart';
import 'package:flutter_test/flutter_test.dart';

/// Докачування через справжній HTTP (локальний сервер): із підтримкою Range і без неї.
void main() {
  final data = List<int>.generate(200000, (i) => (i * 31) % 256);
  late HttpServer server;
  late bool ranges;
  late List<String?> asked;

  setUp(() async {
    asked = [];
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((r) async {
      final range = r.headers.value(HttpHeaders.rangeHeader);
      asked.add(range);
      var from = 0;
      if (ranges && range != null) {
        from = int.parse(range.substring('bytes='.length, range.length - 1));
        r.response.statusCode = HttpStatus.partialContent;
      }
      r.response.add(data.sublist(from));
      await r.response.close();
    });
  });
  tearDown(() => server.close(force: true));

  Future<List<int>> resume(int from) async {
    final got = data.sublist(0, from).toList();
    final ok = await AiModelIo.stream('http://127.0.0.1:${server.port}/f', from, (c) async => got.addAll(c), () => false);
    expect(ok, isTrue);
    return got;
  }

  test('206 — докачує лише решту', () async {
    ranges = true;
    expect(await resume(70001), data);
    expect(asked, ['bytes=70001-']);
  });

  test('200 на запит із Range — файл усе одно виходить цілим', () async {
    ranges = false;
    expect(await resume(70001), data);
    expect(await resume(0), data);
  });
}
