// B2.5: зведення лісу на карті — гриби сезону з довідника для такого лісу (без даних спільноти),
// «Прогноз для цього місця» веде в аналіз ділянки.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_client/data/models/catalog.dart';
import 'package:flutter_client/data/models/forest_zone.dart';
import 'package:flutter_client/features/map/forest_summary.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  final catalog = Catalog.parse(File('assets/catalog/catalog.json.gz').readAsBytesSync());
  CatalogSpecies byId(String id) => catalog.species.firstWhere((s) => s.id == id);

  test('Лише їстівні гриби сезону для такого лісу, до трьох, отруйних — ніколи', () {
    for (final type in ['pine', 'spruce', 'oak', 'birch', 'aspen', 'coniferous', 'deciduous', 'mixed']) {
      for (var month = 1; month <= 12; month++) {
        final list = forestSeasonSpecies(catalog.species, type, month);
        expect(list.length, lessThanOrEqualTo(3));
        for (final s in list) {
          expect(s.poisonous, isFalse, reason: '$type/$month: ${s.id}');
          expect(['edible', 'conditionally_edible'], contains(s.edibility), reason: s.id);
          expect(s.months, contains(month), reason: '$type/$month: ${s.id} не в сезоні');
        }
      }
    }
  });

  test('Порода важливіша: у вересні в сосняку — гриби соснових лісів, у березняку — березових', () {
    final pine = forestSeasonSpecies(catalog.species, 'pine', 9);
    expect(pine, isNotEmpty);
    expect(pine.first.tree, contains('pine'));
    final birch = forestSeasonSpecies(catalog.species, 'birch', 9);
    expect(birch, isNotEmpty);
    expect(birch.first.tree, contains('birch'));
    // гриб ялинників у сосняк не потрапляє (якщо він не «хвойних/мішаних» загалом)
    for (final s in pine) {
      expect(s.tree.contains('pine') || s.tree.contains('coniferous') || s.tree.contains('mixed'), isTrue, reason: s.id);
    }
  });

  test('Невідомий тип лісу чи зима — порожньо (картка без розділу)', () {
    expect(forestSeasonSpecies(catalog.species, null, 9), isEmpty);
    expect(forestSeasonSpecies(catalog.species, 'pine', 1), everyElement(predicate<CatalogSpecies>((s) => s.months.contains(1))));
    expect(byId('boletus_edulis').poisonous, isFalse);
  });

  testWidgets('Картка: тип і вік, площа, гриби сезону — дотик відкриває вид; «Прогноз для цього місця»', (tester) async {
    const zone = ForestZone(
      id: '1',
      forestType: 'pine',
      standAgeYears: 60,
      typeLabel: 'Сосновий ліс',
      typeColor: Color(0xff2e7d32),
      polygons: [],
      areaLabel: '≈ 12 га',
    );
    final opened = <String>[];
    var analyzed = 0, closed = 0;
    final species = forestSeasonSpecies(catalog.species, 'pine', 9);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ForestSummaryCard(
          zone: zone,
          species: species,
          onClose: () => closed++,
          onSpecies: opened.add,
          onAnalyze: () => analyzed++,
        ),
      ),
    ));
    expect(find.text('Сосновий ліс, ~60 р.'), findsOneWidget);
    expect(find.text('≈ 12 га'), findsOneWidget);
    expect(find.text('Зараз у сезоні в такому лісі'), findsOneWidget);
    await tester.tap(find.byKey(ValueKey('forest-species-${species.first.id}')));
    await tester.tap(find.byKey(const ValueKey('forest-analyze')));
    await tester.tap(find.byKey(const ValueKey('forest-close')));
    expect(opened, [species.first.id]);
    expect([analyzed, closed], [1, 1]);
    expect(find.textContaining('тук'), findsNothing, reason: 'без даних спільноти');
  });
}
