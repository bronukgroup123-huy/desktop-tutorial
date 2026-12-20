// PO 2026-12-20: міні-картка в «Розпізнати» — колір знизу, що згасає вгору до назви:
// отруйні — червоні, їстівні — зелені, червонокнижні — золоті; небезпека перемагає Червону книгу.
import 'package:flutter/material.dart';
import 'package:flutter_client/data/models/catalog.dart';
import 'package:flutter_client/features/catalog/catalog_browser.dart';
import 'package:flutter_client/features/recognize/recognize_screen.dart';
import 'package:flutter_test/flutter_test.dart';

CatalogSpecies sp(String edibility, {bool red = false}) => CatalogSpecies.fromJson({
      'id': 'x_$edibility${red ? '_red' : ''}',
      'name': 'Гриб',
      'latin': 'Fungus testus',
      'edibility': edibility,
      'red_listed': red,
    });

void main() {
  test('кольори: смертельно отруйний темніший і сягає вище за отруйний; небезпека перемагає Червону книгу', () {
    final deadly = cardTone(sp('deadly_poisonous'))!;
    final poison = cardTone(sp('poisonous'))!;
    expect(deadly.color, 0xff8e1b1b);
    expect(poison.color, 0xffc62828);
    expect(deadly.strength, greaterThan(poison.strength));
    expect(deadly.reach, greaterThan(poison.reach));
    expect(cardTone(sp('edible'))!.color, 0xff2e7d32);
    expect(cardTone(sp('conditionally_edible'))!.label, 'Умовно їстівний');
    // червонокнижні: неотруйний — золото; отруйний — червоний
    expect(cardTone(sp('edible', red: true))!.label, 'Червонокнижний');
    expect(cardTone(sp('poisonous', red: true))!.label, 'Отруйний');
    expect(cardTone(sp('deadly_poisonous', red: true))!.label, 'Смертельно отруйний');
    // без кольору
    expect(cardTone(sp('inedible')), isNull);
    expect(cardTone(sp('unknown')), isNull);
  });

  Future<void> card(WidgetTester tester, CatalogSpecies s) => tester.pumpWidget(MaterialApp(
        home: Center(child: SizedBox(width: 180, height: 240, child: CatalogCard(species: s))),
      ));

  testWidgets('низ картки — градієнт знизу (колір) угору (прозоро), підпис на білій плашці', (tester) async {
    final s = sp('poisonous', red: true);
    await card(tester, s);
    final box = tester.widget<DecoratedBox>(find.byKey(ValueKey('catalog-card-tone-${s.id}')));
    final g = (box.decoration as BoxDecoration).gradient! as LinearGradient;
    expect(g.begin, Alignment.bottomCenter);
    expect(g.colors.first.a, greaterThan(0.25));
    expect(g.colors.last.a, 0);
    expect(g.colors.first.toARGB32() & 0xffffff, 0xc62828, reason: 'червоний, не золотий');
    expect(find.text('Отруйний'), findsOneWidget);
    final badge = tester.widget<EdibilityBadge>(find.byType(EdibilityBadge));
    expect(badge.onTint, isTrue);
  });

  testWidgets('неїстівний — звичайна біла картка без кольору', (tester) async {
    final s = sp('inedible');
    await card(tester, s);
    final box = tester.widget<DecoratedBox>(find.byKey(ValueKey('catalog-card-tone-${s.id}')));
    expect((box.decoration as BoxDecoration).gradient, isNull);
    expect(find.text('Неїстівний'), findsOneWidget);
  });

  test('мох — плитка з assets', () {
    expect(kMossAsset, 'assets/textures/moss.webp');
  });
}
