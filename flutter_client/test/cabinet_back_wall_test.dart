import 'package:flutter/material.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/features/profile/trophy_cabinet.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'support/memory_store.dart';

/// Задня стінка шафи трофеїв (PO 2026-12-13): перемикач на рамі, зберігається лише на цьому телефоні.

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('Перемикач у налаштуваннях шафи вимикає задню стінку й запам\'ятовує це на телефоні', (tester) async {
    final store = MemoryStore();
    late WidgetRef r;
    await tester.pumpWidget(ProviderScope(
      overrides: [localStoreProvider.overrideWithValue(store)],
      child: MaterialApp(
        home: Consumer(builder: (context, ref, _) {
          r = ref;
          return Scaffold(body: Center(child: ElevatedButton(onPressed: () => showCabinetSettings(context), child: const Text('open'))));
        }),
      ),
    ));
    expect(r.read(cabinetBackWallProvider), isTrue, reason: 'типово стінка є');
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('cabinet-settings')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('cabinet-back-wall')));
    await tester.pumpAndSettle();
    expect(r.read(cabinetBackWallProvider), isFalse);
    expect((await store.read(cabinetBackWallKey))?.data, false, reason: 'збережено на телефоні');

    // новий запуск: прочитали з телефону
    final c = ProviderContainer(overrides: [localStoreProvider.overrideWithValue(store)]);
    addTearDown(c.dispose);
    c.read(cabinetBackWallProvider);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    expect(c.read(cabinetBackWallProvider), isFalse);
  });

  testWidgets('«Прибрати трофеї» — у тих самих налаштуваннях, типово вимкнено, запам\'ятовується на телефоні', (tester) async {
    final store = MemoryStore();
    late WidgetRef r;
    await tester.pumpWidget(ProviderScope(
      overrides: [localStoreProvider.overrideWithValue(store)],
      child: MaterialApp(
        home: Consumer(builder: (context, ref, _) {
          r = ref;
          return Scaffold(body: Center(child: ElevatedButton(onPressed: () => showCabinetSettings(context), child: const Text('open'))));
        }),
      ),
    ));
    expect(r.read(cabinetHiddenProvider), isFalse, reason: 'типово шафа на стіні');
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('cabinet-hidden')));
    await tester.pumpAndSettle();
    expect(r.read(cabinetHiddenProvider), isTrue);
    expect(r.read(cabinetBackWallProvider), isTrue, reason: 'інше налаштування не зачепило');
    expect((await store.read(cabinetHiddenKey))?.data, true);
  });

  testWidgets('Шафа без задньої стінки малюється без винятків', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 320,
          child: TrophyCabinet(
            style: cabinetFor(null),
            header: const CabinetHeader(title: 'Трофеї', count: '1 з 2', endPadding: 26),
            shelves: const [(label: 'Полиця', items: [])],
            backWall: false,
          ),
        ),
      ),
    ));
    expect(find.text('Трофеї'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
