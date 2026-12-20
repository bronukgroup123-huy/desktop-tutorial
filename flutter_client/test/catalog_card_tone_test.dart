// PO 2026-12-20: міні-картка в «Розпізнати» — колір знизу, що згасає вгору до назви:
// отруйні — червоні, їстівні — зелені, червонокнижні — золоті; небезпека перемагає Червону книгу.
import 'package:flutter/material.dart';
import 'package:flutter_client/data/models/catalog.dart';
import 'package:flutter_client/features/catalog/catalog_browser.dart';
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
    expect(kMossFringeAsset, 'assets/textures/moss_fringe.webp');
    expect(kMossSideAsset, 'assets/textures/moss_side.webp');
  });

  testWidgets('картка виростає з моху: кромка внизу, ширша за картку, не ловить дотиків', (tester) async {
    final s = sp('edible');
    await card(tester, s);
    final moss = find.byKey(ValueKey('catalog-card-moss-${s.id}'));
    expect(moss, findsOneWidget);
    final cardRect = tester.getRect(find.byType(CatalogCard));
    final mossRect = tester.getRect(moss);
    expect(mossRect.width, greaterThan(cardRect.width), reason: 'виходить за краї');
    expect(mossRect.width - cardRect.width, lessThan(20), reason: 'не лізе на сусідню картку (проміжок 10)');
    expect(mossRect.bottom, greaterThan(cardRect.bottom));
    expect(mossRect.top, lessThan(cardRect.bottom));
    // мох не закриває позначку їстівності
    final badge = tester.getRect(find.byType(EdibilityBadge));
    expect(cardRect.bottom - badge.bottom, greaterThanOrEqualTo(kMossFringeClearance - 1));
    // верх: мох звисає з верхнього краю, трохи над карткою
    final top = tester.getRect(find.byKey(ValueKey('catalog-card-moss-top-${s.id}')));
    expect(top.top, lessThan(cardRect.top));
    expect(top.bottom, greaterThan(cardRect.top));
    expect(top.bottom - cardRect.top, lessThan(40), reason: 'не закриває фото гриба');
    // боки: мох по лівому й правому краю, трохи назовні, не закриває текст
    final l = tester.getRect(find.byKey(ValueKey('catalog-card-moss-left-${s.id}')));
    final r = tester.getRect(find.byKey(ValueKey('catalog-card-moss-right-${s.id}')));
    expect(l.left, lessThan(cardRect.left));
    expect(r.right, greaterThan(cardRect.right));
    expect(r.right - cardRect.right, lessThan(10), reason: 'не лізе на сусідню картку');
    final name = tester.getRect(find.text('Гриб'));
    expect(name.left, greaterThanOrEqualTo(l.right - 3), reason: 'назва не під бічним мохом');
    // дотик по моху відкриває картку
    expect(find.descendant(of: find.byType(IgnorePointer), matching: moss), findsOneWidget);
  });

  test('мох розпаковується в розмірі екрана, не більше файлу (PO: «Мох на фоні 6 Мб?»)', () {
    // телефон 2.625: плитка 360 dp → 945 px (≈ 3.4 МБ замість 6)
    expect(mossTileWidth(2.625), 945);
    expect(mossTileScale(2.625) * kMossTileDp, closeTo(945, 0.01));
    // дуже щільний екран — не більше за файл
    expect(mossTileWidth(4), kMossTilePx);
    expect((mossTile(2.625) as ResizeImage).width, 945);
    expect((mossFringe(2.625, 412) as ResizeImage).width, lessThan(kMossFringePx));
    expect((mossSide(2.625, kMossSideWidth) as ResizeImage).height, lessThanOrEqualTo(kMossSidePx));
  });

  test('дзеркало моху стабільне для виду і різне між видами', () {
    expect(mossFlipped('boletus_edulis'), mossFlipped('boletus_edulis'));
    final ids = ['a', 'b', 'c', 'd', 'e', 'f'];
    expect(ids.map(mossFlipped).toSet(), {true, false});
  });
}
