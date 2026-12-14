import 'package:flutter/material.dart';
import 'package:flutter_client/core/app_theme.dart';
import 'package:flutter_client/data/models/trophies.dart';
import 'package:flutter_client/features/profile/cabin_sheet.dart';
import 'package:flutter_client/features/profile/trophies_view.dart';
import 'package:flutter_client/features/profile/trophy_cabinet.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(void Function(BuildContext) open) => ProviderScope(
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(body: Builder(builder: (c) => TextButton(onPressed: () => open(c), child: const Text('open')))),
      ),
    );

void main() {
  // PO 2026-12-14: налаштування шафи й картка трофея — у стилі хатинки, а не білий аркуш
  testWidgets('Картка трофея — пергамент у дерев\'яній рамі, прогрес медовою смужкою', (tester) async {
    final t = Trophy.fromJson({'id': 'basket', 'title': 'Грибний кошик', 'tier': 'silver', 'tier_label': 'Срібло', 'how_label': '10 підтверджених знахідок', 'earned': false, 'earned_at': null, 'progress_label': '7 з 10', 'progress': 0.7, 'soon': false});
    await tester.pumpWidget(_host((c) => showTrophySheet(c, t)));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('cabin-sheet')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('cabin-sheet')), matching: find.byKey(const ValueKey('trophy-sheet'))), findsOneWidget);
    expect(find.byType(CabinSheetProgress), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    final sheet = tester.widget<BottomSheet>(find.byType(BottomSheet));
    expect(sheet.backgroundColor, Colors.transparent, reason: 'білого фону під пергаментом немає');
    expect(tester.widget<Text>(find.text('Грибний кошик')).style?.color, kSheetInk);
  });

  testWidgets('Налаштування шафи — у тій самій рамі; перемикачі медові', (tester) async {
    await tester.pumpWidget(_host((c) => showCabinetSettings(c)));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byKey(const ValueKey('cabin-sheet')), matching: find.byKey(const ValueKey('cabinet-settings'))), findsOneWidget);
    expect(find.byType(CabinSheetTitle), findsOneWidget);
    final ctx = tester.element(find.byKey(const ValueKey('cabinet-back-wall')));
    expect(Theme.of(ctx).switchTheme.trackColor?.resolve({WidgetState.selected}), kSheetHoney);
    expect(Theme.of(ctx).listTileTheme.titleTextStyle?.color, kSheetInk);
  });
}
