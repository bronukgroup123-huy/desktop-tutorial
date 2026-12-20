import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_client/data/models/catalog.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/features/catalog/catalog_browser.dart';
import 'package:flutter_client/features/catalog/catalog_offline.dart';
import 'package:flutter_client/features/catalog/catalog_photo.dart';
import 'package:flutter_client/features/recognize/ai_model.dart';
import 'package:flutter_client/features/recognize/recognition_history.dart';
import 'package:flutter_client/features/recognize/recognize_buttons.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

/// Вкладка «Розпізнати» (UI-014, PO 2026-12-12): пошук на місці заголовка,
/// праворуч «лісове око» (ШІ), кошик (фільтри) і рюкзак (усі фото офлайн);
/// шапка закріплена й під час гортання стає напівпрозорою.

final catalog = Catalog.parse(File('assets/catalog/catalog.json.gz').readAsBytesSync());

class _NotDownloadedAi extends AiModelController {
  @override
  AiModelState build() => const AiModelState(
        checked: true,
        remote: AiModelManifest(
          version: 'v1',
          files: [AiModelFile(name: 'model.onnx', size: 180 * 1024 * 1024, sha256: 'x')],
          imageSize: 224,
          mean: [0.5, 0.5, 0.5],
          std: [0.5, 0.5, 0.5],
          species: 120,
        ),
      );
}

class _Offline extends CatalogOfflineController {
  _Offline(this.s);
  final CatalogOfflineState s;
  @override
  CatalogOfflineState build() => s;
}

Widget app({CatalogOfflineState offline = const CatalogOfflineState(checked: true, total: 100)}) => ProviderScope(
      key: ObjectKey(offline), // новий стан — новий контейнер (overrideWith не оновлюється на льоту)
      overrides: [
        catalogProvider.overrideWith((ref) => catalog),
        aiModelProvider.overrideWith(_NotDownloadedAi.new),
        catalogOfflineProvider.overrideWith(() => _Offline(offline)),
        recognitionHistoryProvider.overrideWith((ref) async => const <HistoryEntry>[]),
      ],
      child: const MaterialApp(home: Scaffold(body: CatalogBrowser())),
    );

double headerAlpha(WidgetTester tester) {
  final box = tester.widget<DecoratedBox>(find.byKey(const ValueKey('catalog-header')));
  return (box.decoration as BoxDecoration).color!.a;
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  setUp(() {
    CatalogPhotoCache.clear();
    CatalogPhotoCache.fetcher = (_) async => null;
    CatalogPhotoCache.directory = () async => null;
  });

  testWidgets('Шапка: пошук і три кнопки; без старого банера ШІ й заголовка', (tester) async {
    await tester.pumpWidget(app());
    await tester.pump();
    expect(find.byKey(const ValueKey('catalog-search')), findsOneWidget);
    expect(find.byKey(const ValueKey('ai-eye')), findsOneWidget);
    expect(find.byKey(const ValueKey('catalog-filters')), findsOneWidget);
    expect(find.byKey(const ValueKey('catalog-offline-open')), findsOneWidget);
    // ШІ ще не завантажено — на оці стрілка ↓; фото не на телефоні — стрілка на рюкзаку
    expect(find.byKey(const ValueKey('ai-eye-missing')), findsOneWidget);
    expect(find.byKey(const ValueKey('catalog-offline-missing')), findsOneWidget);
    expect(find.byKey(const ValueKey('ai-banner')), findsNothing);
    expect(find.byKey(const ValueKey('offline-card')), findsNothing);
    expect(find.text('Довідник грибів'), findsNothing);
    // жодних розмиттів під шапкою — гортання лишається плавним
    expect(find.byType(BackdropFilter), findsNothing);
  });

  testWidgets('Око → панель ШІ з банером і історією', (tester) async {
    await tester.pumpWidget(app());
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('ai-eye')));
    await tester.pump(const Duration(milliseconds: 500)); // затвор
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ai-sheet')), findsOneWidget);
    expect(find.byKey(const ValueKey('ai-banner')), findsOneWidget);
    expect(find.byKey(const ValueKey('history-open')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('history-open')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ai-sheet')), findsNothing);
    expect(find.byType(BottomSheet), findsOneWidget, reason: 'відкрилась історія розпізнавань');
  });

  testWidgets('Рюкзак → панель завантаження фото; під час завантаження — відсотки, потім галочка', (tester) async {
    await tester.pumpWidget(app());
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('catalog-offline-open')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('offline-card')), findsOneWidget);
    expect(find.byKey(const ValueKey('offline-download')), findsOneWidget);

    await tester.pumpWidget(app(
        offline: const CatalogOfflineState(
            checked: true, total: 100, downloading: true, done: 1, planned: 4, bytesDone: 40, bytesPlanned: 100)));
    await tester.pump();
    expect(find.byKey(const ValueKey('catalog-offline-percent')), findsOneWidget);

    await tester.pumpWidget(app(offline: const CatalogOfflineState(checked: true, total: 100, saved: 100, thumbsSaved: true)));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('catalog-offline-done')), findsOneWidget);
    expect(find.byKey(const ValueKey('catalog-offline-missing')), findsNothing);
  });

  testWidgets('Під час гортання шапка лишається зверху й темніє тінню моху, кнопки на місці', (tester) async {
    await tester.pumpWidget(app());
    await tester.pump();
    // на моху (PO 2026-12-20): угорі шапка прозора — видно мох
    expect(headerAlpha(tester), closeTo(0, 0.01));
    final top = tester.getTopLeft(find.byKey(const ValueKey('catalog-search'))).dy;
    await tester.drag(find.byKey(const ValueKey('catalog-browser')), const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(headerAlpha(tester), closeTo(kCatalogHeaderScrolledAlpha, 0.01));
    expect(find.byKey(const ValueKey('ai-eye')).hitTestable(), findsOneWidget);
    expect(find.byKey(const ValueKey('catalog-filters')).hitTestable(), findsOneWidget);
    expect(find.byKey(const ValueKey('catalog-offline-open')).hitTestable(), findsOneWidget);
    expect(tester.getTopLeft(find.byKey(const ValueKey('catalog-search'))).dy, lessThanOrEqualTo(top),
        reason: 'шапка закріплена, пошук не поїхав зі сторінкою');
  });

  testWidgets('Набір у пошуку: кнопки ховаються, «Скасувати» очищає', (tester) async {
    await tester.pumpWidget(app());
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('catalog-search')));
    await tester.pump();
    expect(find.byKey(const ValueKey('catalog-search-cancel')), findsOneWidget);
    expect(find.byKey(const ValueKey('ai-eye')), findsNothing);
    await tester.enterText(find.byKey(const ValueKey('catalog-search')), 'зимовий');
    await tester.pump();
    expect(find.byKey(const ValueKey('catalog-count')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('catalog-search-cancel')));
    await tester.pump();
    expect(find.byKey(const ValueKey('catalog-search-cancel')), findsNothing);
    expect(find.byKey(const ValueKey('ai-eye')), findsOneWidget);
    expect(find.byKey(const ValueKey('catalog-count')), findsNothing);
  });

  testWidgets('«Зменшити анімацію» — око не кліпає саме (немає таймера)', (tester) async {
    await tester.pumpWidget(MediaQuery(
      data: const MediaQueryData(disableAnimations: true),
      child: app(),
    ));
    await tester.pump();
    await tester.pump(kEyeBlinkEvery + const Duration(seconds: 1));
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}
