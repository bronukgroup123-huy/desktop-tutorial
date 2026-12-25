import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_client/core/perf_lab.dart';
import 'package:flutter_client/core/ui.dart' show RenderWholeWords, WholeWordsText;
import 'package:flutter_client/data/models/me.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/features/analysis/analysis_result_view.dart' show tempRange, tempRest;
import 'package:flutter_client/features/profile/settings_screen.dart';

import 'profile_test.dart' show FakeMe, registered;
import 'safety_test.dart' show frames;
import 'support/memory_store.dart';

void main() {
  tearDown(() => perfLab.value = const PerfLabFlags());

  testWidgets('Лабораторія продуктивності: схована, 7 дотиків до таблички — відкрито; перемикачі; «Сховати» — усе як було',
      (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        localStoreProvider.overrideWithValue(MemoryStore()),
        meProvider.overrideWith(() => FakeMe(Me.fromJson(registered()))),
      ],
      child: const MaterialApp(home: ProfileSettingsScreen()),
    ));
    await frames(tester);
    expect(find.byKey(const ValueKey('perf-lab')), findsNothing);

    // 6 дотиків — ще ні
    for (var i = 0; i < 6; i++) {
      await tester.tap(find.byKey(const ValueKey('perf-lab-unlock')));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(perfLab.value.unlocked, isFalse);
    await tester.tap(find.byKey(const ValueKey('perf-lab-unlock')));
    await frames(tester);
    expect(perfLab.value.unlocked, isTrue);

    final list = find.descendant(of: find.byKey(const ValueKey('settings-list')), matching: find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(find.byKey(const ValueKey('perf-lab-nav-blur')), 200, scrollable: list);
    await tester.ensureVisible(find.byKey(const ValueKey('perf-lab-nav-blur-switch')));
    await tester.pump();
    expect(perfLab.value.navBlur, isTrue);
    await tester.tap(find.byKey(const ValueKey('perf-lab-nav-blur-switch')));
    await tester.pump();
    expect(perfLab.value.navBlur, isFalse);
    await tester.ensureVisible(find.byKey(const ValueKey('perf-lab-weather-anim-switch')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('perf-lab-weather-anim-switch')));
    await tester.pump();
    expect(perfLab.value.weatherAnim, isFalse);

    await tester.scrollUntilVisible(find.byKey(const ValueKey('perf-lab-hide')), 200, scrollable: list);
    await tester.ensureVisible(find.byKey(const ValueKey('perf-lab-hide')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('perf-lab-hide')));
    await frames(tester);
    expect(perfLab.value, const PerfLabFlags());
    expect(find.byKey(const ValueKey('perf-lab')), findsNothing);
  });

  test('Температура в записці — один рядок; решта — у «Погода докладно»', () {
    expect(tempRange('0°…9°, у середньому 4° за тиждень'), '0°…9°');
    expect(tempRest('0°…9°, у середньому 4° за тиждень'), 'У середньому 4° за тиждень');
    expect(tempRange('+9…+16°'), '+9…+16°');
    expect(tempRest('+9…+16°'), isNull);
  });

  testWidgets('Слова не рвуться посередині: найдовше слово не влазить — шрифт менший', (tester) async {
    const style = TextStyle(fontSize: 20);
    Future<double> fontIn(double width) async {
      await tester.pumpWidget(MaterialApp(
        home: Center(child: SizedBox(width: width, child: const WholeWordsText('Низька ймовірність', style: style))),
      ));
      return 20 * tester.renderObject<RenderWholeWords>(find.byType(WholeWordsText).evaluate().isEmpty ? find.byType(Text) : find.descendant(of: find.byType(WholeWordsText), matching: find.byWidgetPredicate((w) => w.runtimeType.toString() == '_WholeWords'))).scale;
    }

    expect(await fontIn(400), 20);
    final small = await fontIn(180);
    expect(small, lessThan(20));
    // найдовше слово тепер уміщається в рядок
    final tp = TextPainter(
      text: TextSpan(text: 'ймовірність', style: TextStyle(fontSize: small)),
      textDirection: TextDirection.ltr,
    )..layout();
    expect(tp.width, lessThanOrEqualTo(180));
    tp.dispose();
  });
}
