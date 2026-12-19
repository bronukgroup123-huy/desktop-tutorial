// Усі екрани вітрини (tool/screens/gallery_test.dart) — у тих самих умовах, що й layout_stress_test:
// малий телефон, великий шрифт, альбомна орієнтація. Без переповнень і винятків побудови.
// Так спіймали «Умови використання», вибір області й плитки днів аналізу (2026-12-19), які
// на 360×640 зі шрифтом ×2 ховали кнопку чи список.
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../tool/screens/gallery_test.dart' show galleryScreens, gallerySetUp;
import 'layout_stress_test.dart' show pumpStress, stressCases;

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  setUp(gallerySetUp);

  for (final (name, screen, overrides) in galleryScreens()) {
    for (final c in stressCases) {
      testWidgets('$name: ${c.name} — без переповнення', (tester) async {
        await pumpStress(tester, screen(), c, overrides: overrides());
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 150));
        expect(tester.takeException(), isNull);
      });
    }
  }
}
