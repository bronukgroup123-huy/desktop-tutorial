// QA-011: застосунок і тести читають час лише через `clock.now()` з core/app_clock.dart,
// інакше набір не можна прогнати в іншій даті (TEST_NOW): «сьогодні» в тесті й у
// застосунку мусять бути одним днем.
import 'dart:io';

import 'package:flutter_client/core/app_clock.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('у lib/ і test/ немає прямого DateTime.now — лише clock.now() з core/app_clock.dart', () {
    const allowed = {'app_clock.dart', 'flutter_test_config.dart', 'clock_guard_test.dart'};
    final bad = <String>[];
    final files = [Directory('lib'), Directory('test')].expand((d) => d.listSync(recursive: true)).whereType<File>();
    for (final f in files) {
      if (!f.path.endsWith('.dart') || allowed.contains(f.uri.pathSegments.last)) continue;
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final l = lines[i].trimLeft();
        if (l.startsWith('//')) continue;
        if (RegExp(r'DateTime\.(now|timestamp)\b').hasMatch(l) || l.contains('package:clock/')) {
          bad.add('${f.path}:${i + 1}');
        }
      }
    }
    expect(bad, isEmpty, reason: 'замініть на clock.now() з core/app_clock.dart');
  });

  test('TEST_NOW доходить до тестів', () {
    final at = Platform.environment['TEST_NOW'];
    if (at == null || at.isEmpty) return;
    expect(clock.now().difference(DateTime.parse(at)).inMinutes.abs(), lessThan(60));
  });

  testWidgets('TEST_NOW доходить і до віджет-тестів', (tester) async {
    final at = Platform.environment['TEST_NOW'];
    if (at == null || at.isEmpty) return;
    expect(clock.now().difference(DateTime.parse(at)).inMinutes.abs(), lessThan(60));
  });
}
