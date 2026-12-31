import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_client/data/models/analysis.dart';
import 'package:flutter_client/features/forecast/home_widget_sync.dart';

import 'analysis_days_test.dart' show daysJson;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Віджет на головному екрані: ділянка, рівень сьогодні, найкращий гриб і день; без повторів', () async {
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('home_widget'),
      (call) async {
        calls.add(call);
        return true;
      },
    );
    HomeWidgetSync.reset();
    final result = AnalysisResult.fromJson(daysJson());
    final area = AnalysisArea.fromJson({
      'id': 'a', 'slot': 1, 'lat': 50.4, 'lng': 30.5, 'size_km': 5, 'size_label': '5×5 км', 'title': 'Броники',
    });
    await HomeWidgetSync.update(area, result, now: DateTime(2026, 11, 15, 9, 5));
    final saved = {
      for (final c in calls.where((c) => c.method == 'saveWidgetData'))
        (c.arguments as Map)['id']: (c.arguments as Map)['data'],
    };
    expect(saved['title'], 'Броники');
    expect(saved['level'], 'Сьогодні: низька ймовірність');
    expect(saved['species'], 'Найкращий: Опеньок');
    expect(saved['best'], 'Найкращий день: завтра');
    expect(saved['updated'], 'Оновлено 09:05');
    expect(calls.where((c) => c.method == 'updateWidget').length, 1);

    // ті самі дані — не перезаписуємо
    calls.clear();
    await HomeWidgetSync.update(area, result, now: DateTime(2026, 11, 15, 10, 0));
    expect(calls, isEmpty);
  });
  test('four simultaneous updates with unchanged labels write only once', () async {
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('home_widget'),
      (call) async {
        calls.add(call);
        await Future<void>.delayed(Duration.zero);
        return true;
      },
    );
    HomeWidgetSync.reset();
    final result = AnalysisResult.fromJson(daysJson());
    final area = AnalysisArea.fromJson({
      'id': 'a', 'slot': 1, 'lat': 50.4, 'lng': 30.5, 'size_km': 5, 'size_label': '5×5 км', 'title': 'Броники',
    });
    await Future.wait(List.generate(4, (_) => HomeWidgetSync.update(area, result)));
    expect(calls.where((c) => c.method == 'saveWidgetData').length, 5);
    expect(calls.where((c) => c.method == 'updateWidget').length, 1);
  });

  test('clear waits for pending writes and newer update is ordered after clear', () async {
    final saved = <String, dynamic>{};
    final titles = <dynamic>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('home_widget'),
      (call) async {
        await Future<void>.delayed(Duration.zero);
        if (call.method == 'saveWidgetData') {
          final a = call.arguments as Map;
          saved[a['id'] as String] = a['data'];
        } else if (call.method == 'updateWidget') {
          titles.add(saved['title']);
        }
        return true;
      },
    );
    HomeWidgetSync.reset();
    final result = AnalysisResult.fromJson(daysJson());
    AnalysisArea area(String title) => AnalysisArea.fromJson({
      'id': title, 'slot': 1, 'lat': 50.4, 'lng': 30.5, 'size_km': 5, 'size_label': '5×5 км', 'title': title,
    });
    await Future.wait([
      HomeWidgetSync.update(area('old'), result),
      HomeWidgetSync.clear(),
      HomeWidgetSync.update(area('new'), result),
    ]);
    expect(titles, ['old', null, 'new']);
    expect(saved['title'], 'new');
  });

}
