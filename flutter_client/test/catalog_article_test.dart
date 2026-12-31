import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_client/core/app_clock.dart';
import 'package:flutter_client/data/models/catalog.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/features/catalog/catalog_article.dart';
import 'package:flutter_client/features/catalog/catalog_browser.dart';
import 'package:flutter_client/features/catalog/catalog_description.dart';
import 'package:flutter_client/features/catalog/catalog_forecast_link.dart';
import 'package:flutter_client/features/catalog/catalog_photo.dart';
import 'package:flutter_client/features/catalog/oblast_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'catalog_test.dart' show catalog;
import 'data/analysis_test.dart' show resultJson;
import 'forecast_test.dart' show areaJson, overview;

/// Ділянка з результатом, де найкращий гриб — білий (data/analysis_test.dart).
Map<String, dynamic> areaWithEdulis() => {...areaJson(withResult: true), 'last_result': resultJson()};

final oblasts = parseOblasts(File('assets/catalog/ukraine_oblasts.json').readAsStringSync());

String norm(String s) => s
    .replaceAll('**', '')
    .replaceAll(RegExp(r'^\s*[✅❌]\s*'), '')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// Фрагменти книжкового тексту, які мають бути на екрані дослівно (згорнуті кулінарні розділи
/// перевіряються окремо — їхній вміст будується лише після розгортання).
List<String> expectedFragments(CatalogSpecies sp) {
  final out = <String>[];
  for (final s in descSections(sp.description)) {
    final kind = articleKind(s);
    if (kind == ArticleKind.culinary || kind == ArticleKind.recipes) continue;
    if (s.emoji != '🍄' && s.title != null) out.add(s.title!);
    var firstTableRow = true;
    for (final raw in s.lines) {
      final t = raw.trim();
      if (t.isEmpty || t == sp.name.trim()) continue;
      if (raw.contains('\t')) {
        final cells = raw.split(RegExp(r'\t+')).map((c) => c.trim()).where((c) => c.isNotEmpty).toList();
        // Шапка таблиці «Параметр | Опис…» / «Питання | Відповідь» — плитки й картки її замінюють.
        final skipHeader = firstTableRow && (kind == ArticleKind.where || kind == ArticleKind.memo) && DescTable.hasHeader([cells, cells]);
        firstTableRow = false;
        if (skipHeader) continue;
        for (final c in cells) {
          // «🌲 Де росте?» у плитці — емодзі окремо від ключа.
          out.add(kind == ArticleKind.where ? c.replaceFirst(RegExp(r'^[^\p{L}\p{N}\s]+\s*', unicode: true), '') : c);
        }
        continue;
      }
      final line = t.replaceFirst(descBullet, '');
      final kv = descKv.firstMatch(line);
      if (kv != null) {
        out
          ..add(kv.group(1)!)
          ..add(kv.group(2)!);
      } else {
        out.add(line);
      }
    }
  }
  return [for (final f in out) norm(f)]..removeWhere((f) => f.isEmpty);
}

Widget host(Widget child) => ProviderScope(
      overrides: [
        catalogProvider.overrideWith((ref) => catalog),
        oblastsProvider.overrideWith((ref) => oblasts),
      ],
      child: MaterialApp(home: Scaffold(body: SingleChildScrollView(child: child))),
    );

String screenText(WidgetTester tester) => norm([
      for (final w in tester.allWidgets)
        if (w is RichText) w.text.toPlainText(includePlaceholders: false),
    ].join(' \n '));

void main() {
  test('catalog oblast map skips repaint for equivalent zone sets', () {
    final old = OblastMapPainter(oblasts: oblasts, zones: {'a', 'b'});
    final updates = [
      for (var i = 0; i < 3; i++)
        OblastMapPainter(oblasts: oblasts, zones: {'b', 'a'}),
    ];
    final repaints = updates.where((p) => p.shouldRepaint(old)).length;
    debugPrint('Catalog map repaint decisions for identical zones: $repaints');
    expect(repaints, 0);
    expect(OblastMapPainter(oblasts: oblasts, zones: {'a'}).shouldRepaint(old), isTrue);
    expect(OblastMapPainter(oblasts: {...oblasts}, zones: {'a', 'b'}).shouldRepaint(old), isTrue);
  });

  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  setUp(() {
    CatalogPhotoCache.clear();
    CatalogPhotoCache.fetcher = (_) async => null;
    CatalogPhotoCache.directory = () async => null;
  });

  test('Ролі розділів: статус, небезпека, двійники, паспорт, Червона книга', () {
    DescSection s(String? e, String t) => DescSection(emoji: e, title: t);
    expect(articleKind(s('✅', 'Статус: Їстівний')), ArticleKind.status);
    expect(articleKind(s('⚠️', 'Обережно, двійники!')), ArticleKind.twins);
    expect(articleKind(s('⚠️', 'Смертельно небезпечний двійник — галерина!')), ArticleKind.danger);
    expect(articleKind(s('⚠️', 'З ким можна сплутати')), ArticleKind.confusions);
    expect(articleKind(s('🔍', 'Швидка картка (як визначити)')), ArticleKind.passport);
    expect(articleKind(s(null, 'Чи може ви зламати закон?')), ArticleKind.law);
    expect(articleKind(s(null, 'Чим цікавий?')), ArticleKind.fact);
    expect(articleKind(s('💡', 'Цікавий факт')), ArticleKind.fact);
  });

  test('«Головне»: статус, небезпека, закон, ключова ознака — з тексту книги', () {
    final f = buildArticle(catalog.byId('flammulina_velutipes')!).summary;
    expect(f.status, startsWith('Статус: Їстівний'));
    expect(f.dangers.single.title, startsWith('Смертельно небезпечний двійник'));
    final red = buildArticle(catalog.byId('boletus_aereus')!).summary;
    expect(red.status, 'Природоохоронний статус: Вразливий');
    expect(red.law, isNotNull);
    final poison = buildArticle(catalog.byId('inocybe_geophylla')!).summary;
    expect(poison.status, startsWith('Бейдж:'));
    expect(poison.facts.any((x) => x.startsWith('Симптоми:')), isTrue);
    expect(poison.keyFeature, startsWith('Ключова ознака:'));
  });

  test('Паспорт: схема потрібної частини гриба', () {
    expect(passportGlyph('Шапка').part, 'cap');
    expect(passportGlyph('Капелюх').part, 'cap');
    expect(passportGlyph('Низ шапки (Трубочки)'), (part: 'underside', kind: 'tubes', icon: null));
    expect(passportGlyph('Пластинки').kind, 'gills');
    expect(passportGlyph('Ніжка').part, 'stem');
    expect(passportGlyph("М'якоть").part, 'flesh');
    expect(passportGlyph('Споровий порошок').icon, Icons.grain_rounded);
  });

  test('Паспорт: мальований стікер ознаки — за назвою й текстом рядка, заперечення не вмикають', () {
    // низ шапки
    expect(passportSticker('Низ шапки (Шипи)', 'густі конусоподібні шипи'), 'under_spines');
    expect(passportSticker('Низ шапки (Складки)', 'товсті вилчасті складки'), 'under_folds');
    expect(passportSticker('Низ шапки', 'Шипастий (голчастий). Шипики 2–5 мм'), 'under_spines');
    expect(passportSticker('Низ шапки', 'Трубчастий. Трубочки короткі'), 'under_tubes');
    expect(passportSticker('Низ шапки', 'Пластинки густі, широкі'), 'under_gills');
    expect(passportSticker('Пластинки', 'білуваті → брудно-коричневі.'), 'under_gills');
    expect(passportSticker('Гіменофор', 'відсутній — шапинка мозкоподібна'), isNull);
    // ніжка
    expect(passportSticker('Ніжка', 'біла, з плівчастим кільцем.'), 'stem_ring');
    expect(passportSticker('Ніжка', 'гладенька. Кільця немає. Біля основи є добре розвинена піхва (вольва)'), 'stem_volva');
    expect(passportSticker('Ніжка', 'біла; без кільця та піхви.'), 'stem_plain', reason: 'гладка біла — без кільця й вольви');
    expect(passportSticker('Ніжка', 'Кільце відсутнє.'), isNull);
    expect(passportSticker('Ніжка', 'біла, з коричневою сіточкою.'), 'stem_net');
    expect(passportSticker('Ніжка', 'світла, вкрита бурими лусочками.'), 'stem_scales');
    expect(passportSticker('Ніжка', 'гола, жовта, іноді буро-луската.'), 'stem_colored', reason: '«луската» — не лусочки');
    expect(passportSticker('Ніжка', '1–5 см, біла.'), 'stem_plain');
    expect(passportSticker('Основа', 'мішкоподібна біла вольва.'), 'stem_volva');
    expect(passportSticker('Кільце', 'плівчасте, біле'), 'stem_ring');
    expect(passportSticker('Кільце', 'відсутнє'), isNull);
    // м'якоть
    expect(passportSticker("М'якоть", 'жовта, на зламі швидко синіє'), 'flesh_blue');
    expect(passportSticker("М'якоть", 'біла, на зламі червоніє.'), 'flesh_red');
    expect(passportSticker("М'якоть", 'Сніжно-біла, при розрізанні не змінює колір (не синіє і не рожевіє!)'), 'flesh_white');
    expect(passportSticker('М’якоть', 'Білувата, на зрізі не синіє, не червоніє й не зеленіє.'), 'flesh_white');
    expect(passportSticker("М'якоть", 'жовтувата, щільна'), 'flesh_yellow');
    // решта рядків — без стікера (лишається схема чи значок)
    // шапка — колір за першою згадкою; без кольору — нейтральна
    expect(passportSticker('Шапка', 'Велика, м\'ясиста'), 'cap_neutral');
    expect(passportSticker('Шапка', 'Колір — від світло-коричневого до темно-каштанового.'), 'cap_brown');
    expect(passportSticker('Капелюх', '5–15 см, оливково-зелений, жовтувато-оливковий, іноді майже білий.'), 'cap_olive');
    expect(passportSticker('Шапка', 'Колір — від білого й кремового до вохряно-жовтого.'), 'cap_white');
    expect(passportSticker('Шапка', '3–12 см. Колір — від яєчно-жовтого до світло-оранжевого.'), 'cap_yellow');
    expect(passportSticker('Капелюх', 'яскраво-червоний, з білими пластівцями.'), 'cap_red');
    expect(passportSticker('Шапка', 'яскраво-червона, гладенька, блискуча.'), 'cap_red_plain', reason: 'червона сироїжка — не мухомор');
    expect(passportSticker('Споровий порошок', 'Жовтуватий.'), 'spores_yellow');
    expect(passportSticker('Споровий порошок', 'білий.'), 'spores_white');
    expect(passportSticker('Споровий порошок', 'рожевий.'), 'spores_pink');
    expect(passportSticker('Споровий порошок', 'пурпурово-коричневий.'), 'spores_dark');
    expect(passportSticker("М'якоть", 'М\'ясиста, оранжева, на зрізі зеленіє.'), 'flesh_green');
    expect(passportSticker("М'якоть", 'оранжева, на зрізі зеленіє. Головна ознака — яскраво-оранжевий молочний сік.'), 'flesh_green');
    expect(passportSticker('Місце зростання', 'соснові та мішані ліси, на піщаному ґрунті.'), 'place_pine');
    expect(passportSticker('Ліс/місце', 'листяні ліси, під дубом, буком.'), 'place_oak');
    expect(passportSticker('Ліс/місце', 'ялинові гірські ліси, зрідка на рівнині.'), 'place_spruce');
    expect(passportSticker('Ліс/місце', 'листяні ліси, тільки під березою.'), 'place_tree');
    expect(passportSticker('Місце зростання', 'на ґрунті в лісах.'), 'place_tree');
    // зріз темніє, молочний сік, відбиток спор, запах, смак, місце, ключова ознака
    expect(passportSticker("М'якоть", 'Щільна, біла, на зрізі швидко темніє до синювато-чорної.'), 'flesh_dark');
    expect(passportSticker("М'якоть", 'Біла, під шкіркою темніша, при розрізуванні трохи синіє.'), 'flesh_blue');
    expect(passportSticker("М'якоть", 'біла, на зрізі рожевіє, потім сіріє і чорніє.'), 'flesh_red');
    expect(passportSticker("М'якоть", 'Біла, крихка. На зламі виділяє білий пекучий молочний сік.'), 'milk');
    expect(passportSticker('Молочний сік', 'Білий, пекучо-їдкий.'), 'milk');
    expect(passportSticker('Споровий порошок', 'Оливково-коричневий.'), 'spores_brown');
    expect(passportSticker('Спорова маса', 'темно-коричнева, порошиста'), 'spores_puff');
    expect(passportSticker('Запах', 'Приємний, грибний.'), 'smell');
    expect(passportSticker('Смак', 'Дуже пекучий.'), 'taste');
    expect(passportSticker('Ключова ознака', 'оливково-зелений капелюх'), 'key_feature');
    expect(passportSticker('Головне правило', 'у їжовика низ шипастий'), 'key_feature');
    expect(passportSticker('Місце зростання', 'на гнилій деревині листяних порід, часто на пеньках.'), 'place_wood');
    expect(passportSticker('Місце зростання', 'на луках, пасовищах, узліссях, часто групами.'), 'place_meadow');
    expect(passportSticker('Місце зростання', 'на ґрунті в лісах і на луках.'), 'place_tree');
  });

  test('Паспорт: форма, ніжка без кільця, дощовик і корал — свої стікери', () {
    String? r(String k, String v) => passportStickerRule(k, v);
    // маркер списку в назві рядка не заважає («• Ніжка» = «Ніжка»)
    expect(passportSticker('• Ніжка', '5–10 см, жовтувато-коричнювата, з виразною темно-бурою або чорною сіткою.'), 'stem_net');
    expect(passportSticker('• Молочний сік', 'білий, пекуче-їдкий.'), 'milk');
    expect(passportGlyph('Шапинка').part, 'cap');
    // лисички: «Складочки (не пластинки!)» — складки, не пластинки
    expect(passportSticker('Низ шапки', 'Складочки (не пластинки!) рідкі, з нерівним краєм'), 'under_folds');
    // шапка: форма важливіша за колір
    expect(r('Шапка', '3–6 см у діаметрі, яйцевидна, ячеиста. Колір — жовто-бурий'), 'cap_morel');
    expect(passportSticker('Шапка', '3–6 см у діаметрі, яйцевидна, ячеиста. Колір — жовто-бурий'), 'cap_morel',
        reason: 'сморчок не показуємо гладкою шапкою');
    expect(r('Шапинка', '5–12 см, мозкоподібна, звивиста, некомірчаста (на відміну від сморчка), темно-коричнева.'), 'cap_brain');
    expect(r('Шапка', 'черепашковидна або віяловидна. Колір — білуватий, сіруватий'), 'cap_oyster');
    expect(r('Шапка', 'округлі, лопатеві, розташовуються черепичасто. Оранжева або сірчано-жовта'), 'cap_bracket');
    expect(r('Шапка', '3–12 см, спочатку опукла, згодом лійкоподібна, з хвилясто-лопатевим краєм. Яєчно-жовта'), 'cap_funnel');
    expect(passportSticker('Шапка', '3–12 см, згодом лійкоподібна. Яєчно-жовта'), 'cap_funnel');
    expect(r('Шапка', '2–6 см. Лійковидна, часто з отвором у центрі. Сірувато- або рудувато-коричнева'), 'cap_funnel_dark');
    expect(r('Шапка', '5–20 см, біла, лійкоподібна'), 'cap_funnel_white');
    expect(r('Шапка', '4–10 см, опукла, часом лійковидна. Рожева'), isNot('cap_funnel_white'));
    // колір: у складеному головний — останній; «здебільшого» — не «білий»; сіра — окремо
    expect(passportSticker('Шапка', 'червоно-коричнева, червоно-бура'), 'cap_brown');
    expect(passportSticker('Шапка', 'Сірувато- або брудно-жовта, згодом оливкувата'), 'cap_yellow');
    expect(r('Шапка', 'здебільшого гола, мишачо-сіра'), 'cap_grey');
    expect(passportSticker('Шапка', 'здебільшого гола, мишачо-сіра'), 'cap_grey');
    expect(r('Шапка', 'Колір — сірувато-червонуватий'), 'cap_red_plain');
    expect(passportSticker('Шапка', 'Колір — сірувато-червонуватий'), 'cap_red_plain', reason: 'не малюнок мухомора');
    // ніжка без кільця
    expect(r('Ніжка', '1–5 см, біла.'), 'stem_plain');
    expect(r('Ніжка', '4–8 см, брудно-жовта.'), 'stem_colored');
    expect(r('Ніжка', 'щільна, плавно переходить у шапку. Одноколірна з шапкою.'), 'stem_colored');
    expect(passportSticker('Ніжка', 'Кільце відсутнє.'), isNull, reason: 'колір не названо');
    expect(r('Ніжка', 'Циліндрична, щільна, порожниста.'), 'stem_hollow');
    expect(r('Ніжка', 'Коротка, часто ексцентрична або майже відсутня. Біла.'), 'stem_side');
    expect(r('Ніжка', 'Біла, у верхній частині з дрібними залозистими крапками. Кільця немає.'), 'stem_granules');
    expect(r('Ніжка', 'Зазвичай коротка, потовщена, біла, іноді майже непомітна.'), isNull);
    expect(passportSticker('Ніжка', 'світла, вкрита волокнистою «стружкою» сірого кольору.'), 'stem_scales');
    expect(passportSticker('Ніжка', '5–10 см, червоніє при дотику.'), 'flesh_red');
    // м'якоть, плодове тіло, спори
    expect(passportSticker('М’якоть', 'жовтувата, буріє на зрізі.'), 'flesh_dark');
    expect(r("М'якоть", 'Жовтувата, щільна, з приємним запахом.'), 'flesh_yellow');
    expect(passportSticker("М'якоть", 'У молодих грибів — сніжно-біла. У старих — оливкова, порошиста.'), isNull);
    expect(r('Плодове тіло', 'Кулясте або грушоподібне, без чіткої шапки та ніжки.'), 'body_puffball');
    expect(r('Плодове тіло', 'Кораловидне, гілки товсті.'), 'body_coral');
    expect(r('Спорова маса', 'темно-оливковий порошок'), 'spores_puff');
    expect(passportSticker('Споровий порошок', 'Світло-охряний.'), 'spores_yellow');
  });

  test('Паспорт: форма гриба з усієї картки — корал, дощовик, сморчок, строчок', () {
    String? r(String k, String v, String? body) => passportStickerRule(k, v, body: body);
    expect(passportBody(['Плодове тіло: Кораловидне, гілки товсті.', 'Ніжка: Коротка, білувата.']), 'body_coral');
    expect(passportBody(['Шапинка: мозкоподібна, звивиста.']), 'cap_brain');
    expect(passportBody(['Шапка: опукла, коричнева.', 'Ніжка: біла.']), isNull);
    // корал: «Гіменофор: гладенький» — не пластинки; ніжка — основа корала
    expect(r('Гіменофор', 'Гладенький, вкриває гілки.', 'body_coral'), 'under_smooth');
    expect(passportSticker('Гіменофор', 'Гладенький, вкриває гілки.', body: 'body_coral'), isNot('under_gills'));
    expect(r('Ніжка', 'Коротка, 2–4 см заввишки, білувата.', 'body_coral'), 'stem_coral');
    expect(passportSticker('Ніжка', 'Коротка, білувата.', body: 'body_coral'), 'stem_coral');
    expect(passportSticker('Гіменофор', 'Гладенький, вкриває гілки.', body: 'body_coral'), 'under_smooth');
    expect(passportSticker("М'якоть", 'сніжно-біла', body: 'body_puffball'), 'flesh_puffball');
    expect(passportSticker('Ніжка', 'порожниста', body: 'cap_morel'), 'flesh_morel');
    expect(passportSticker('Ніжка', 'порожниста', body: 'cap_brain'), 'flesh_brain');
    expect(passportSticker("М'якоть", 'біла, восковидна', body: 'cap_brain'), 'flesh_brain');
    expect(passportSticker('Сезон', 'навесні'), 'season');
    expect(passportSticker('Спори', 'бородавчасті'), 'spores_micro');
    // дощовик: м'якоть — розріз молодого дощовика, ніжка — «груша»
    expect(r("М'якоть", 'У молодих грибів — сніжно-біла, пружна.', 'body_puffball'), 'flesh_puffball');
    expect(r('Ніжка', 'Зазвичай коротка, потовщена, біла.', 'body_puffball'), 'stem_puffball');
    // сморчок і строчок: не розріз гриба з шапкою
    expect(r('Ніжка', 'циліндрична, порожниста.', 'cap_morel'), 'flesh_morel');
    expect(r("М'якоть", 'Біла, ніжна.', 'cap_morel'), 'flesh_morel');
    expect(r('Ніжка', 'білувата, порожниста.', 'cap_brain'), 'flesh_brain');
    expect(passportSticker('Гіменофор', 'відсутній — шапинка мозкоподібна', body: 'cap_brain'), 'cap_brain');
    // решта рядків цих карток — як завжди
    expect(passportSticker('Запах', 'Приємний, грибний.', body: 'body_puffball'), 'smell');
  });

  test('Паспорт: колір м\'якоті — названий першим; «пекучий сік» — молочний сік; сезон, спори під мікроскопом', () {
    expect(passportSticker("М'якоть", 'Щільна, жовтувата, з приємним запахом. На зрізі не синіє, не червоніє й не зеленіє.'), 'flesh_yellow');
    expect(passportSticker("М'якоть", 'М\'ясиста, білувата або блідо-жовта, на зрізі не синіє.'), 'flesh_white');
    expect(passportSticker("М'якоть", 'Біла, щільна, товста. Виділяє білий пекучий сік, який на повітрі не змінює колір.'), 'milk');
    expect(passportStickerRule("М'якоть", 'М\'яка, щільна, сірувата або сіра, тонка.'), 'flesh_grey');
    expect(passportStickerRule('Сезон', 'з’являється навесні (травень–червень).'), 'season');
    expect(passportStickerRule('Спори', 'бородавчасті, іржаво-коричневі.'), 'spores_micro');
  });

  test('Паспорт: білі пластинки — стікер висвітлено, щоб не суперечив тексту', () {
    expect(passportStickerPale('under_gills', 'завжди білі — ключова ознака.'), isTrue);
    expect(passportStickerPale('under_gills', 'білуваті → брудно-коричневі.'), isFalse);
    expect(passportStickerPale('under_gills', 'густі, сірчано-жовті'), isFalse);
    expect(passportStickerPale('under_tubes', 'білі'), isFalse);
  });

  test('Паспорт: усі стікери є у застосунку (WebP, прозоре тло)', () {
    for (final name in passportStickers.keys) {
      final f = File(passportStickerAsset(name));
      expect(f.existsSync(), isTrue, reason: f.path);
      final head = f.readAsBytesSync().sublist(0, 16);
      expect(String.fromCharCodes(head.sublist(0, 4)), 'RIFF', reason: name);
      expect(String.fromCharCodes(head.sublist(8, 12)), 'WEBP', reason: name);
    }
  });

  testWidgets('Лисичка: у паспорті — мальований стікер складок', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(host(CatalogArticle(species: catalog.byId('cantharellus_cibarius')!)));
    await tester.pump();
    expect(find.byKey(const ValueKey('passport-sticker-under_folds')), findsOneWidget);
    expect(find.bySemanticsLabel('Складки, що спускаються на ніжку'), findsOneWidget);
  });

  test('Рецепти кроками: нічого з тексту не губиться', () {
    for (final sp in catalog.species) {
      for (final s in descSections(sp.description).where((s) => articleKind(s) == ArticleKind.recipes)) {
        final parsed = parseRecipeSection(s.lines);
        final recipes = parsed.recipes;
        if (recipes.isEmpty) continue;
        final shown = {
          ...parsed.preface,
          for (final r in recipes) ...[r.title, r.ingredientsLabel, r.stepsLabel, ...r.intro, ...r.ingredients, ...r.steps, ...r.notes],
        };
        for (final l in s.lines.map((l) => l.trim()).where((l) => l.isNotEmpty)) {
          final bare = l.replaceFirst(descBullet, '');
          final title = RegExp(r'^\d+\.\s+(.+)$').firstMatch(l)?.group(1);
          expect(shown.contains(bare) || shown.contains(title), isTrue, reason: '${sp.id}: «$l»');
        }
      }
    }
    final edulis = parseRecipes(descSections(catalog.byId('boletus_edulis')!.description)
        .firstWhere((s) => articleKind(s) == ArticleKind.recipes)
        .lines);
    expect(edulis.length, 3);
    expect(edulis.first.ingredients.length, 4);
    expect(edulis.first.steps.length, 6);
  });

  testWidgets('Текст книги — дослівно на екрані для кожного виду (змінюється лише подача)', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    for (final sp in catalog.species) {
      await tester.pumpWidget(host(CatalogArticle(key: ValueKey(sp.id), species: sp)));
      await tester.pump();
      final text = screenText(tester);
      for (final f in expectedFragments(sp)) {
        expect(text.contains(f), isTrue, reason: '${sp.id}: немає «$f»');
      }
    }
  });

  testWidgets('Зимовий опеньок: «Головне», паспорт зі схемами, двійники поруч, плитки, карта, порада маскота', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(host(CatalogArticle(species: catalog.byId('flammulina_velutipes')!)));
    await tester.pump();
    expect(find.byKey(const ValueKey('article-status')), findsOneWidget);
    expect(find.byKey(const ValueKey('article-danger-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('passport-Шапка')), findsOneWidget);
    // шапка — мальований стікер кольору (не схема)
    expect(find.byWidgetPredicate((w) => '${w.key}'.contains('passport-sticker-cap_')), findsOneWidget);
    expect(find.byKey(const ValueKey('article-twins')), findsOneWidget);
    expect(find.byIcon(Icons.cancel_rounded), findsWidgets); // ❌ — значком
    expect(find.byKey(const ValueKey('oblast-map')), findsOneWidget);
    expect(find.textContaining('Поширений: '), findsOneWidget);
    // Кулінарія згорнута; рецепти — кроками з підсвіченим часом
    final acc = find.byKey(const ValueKey('desc-acc-Рецепти'));
    if (acc.evaluate().isNotEmpty) {
      await tester.tap(acc);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const ValueKey('article-recipes')), findsOneWidget);
    }
  });

  testWidgets('Двійник із довідника — дотик веде на його сторінку', (tester) async {
    // У білого гриба двійник «Гірчак» — шукаємо будь-який вид, чий двійник є в довіднику.
    CatalogSpecies? withLink;
    String? twinId;
    for (final sp in catalog.species) {
      final s = descSections(sp.description).where((s) => articleKind(s) == ArticleKind.twins).firstOrNull;
      final head = s?.lines.firstWhere((l) => l.contains('\t'), orElse: () => '');
      final cells = head == null || head.isEmpty ? <String>[] : head.split(RegExp(r'\t+'));
      final twin = cells.length == 3 ? findByName(catalog, cells[2].trim()) : null;
      if (twin != null) {
        withLink = sp;
        twinId = twin.id;
        break;
      }
    }
    expect(withLink, isNotNull);
    await tester.pumpWidget(host(CatalogArticle(species: withLink!)));
    await tester.pump();
    expect(find.byKey(ValueKey('twin-link-$twinId')), findsOneWidget);
  });

  test('Рецепти кроками — у всіх видів з нумерованими рецептами (і зі вступом перед ними)', () {
    var sections = 0;
    for (final sp in catalog.species) {
      for (final s in descSections(sp.description).where((s) => articleKind(s) == ArticleKind.recipes)) {
        final numbered = s.lines.any((l) => RegExp(r'^\d+\.\s').hasMatch(l.trim()));
        if (!numbered) continue;
        sections++;
        final r = parseRecipeSection(s.lines);
        expect(r.recipes, isNotEmpty, reason: sp.id);
        expect(r.recipes.every((x) => x.steps.isNotEmpty), isTrue, reason: sp.id);
      }
    }
    expect(sections, greaterThanOrEqualTo(60));
    final rufescens = parseRecipeSection(descSections(catalog.byId('hydnum_rufescens')!.description)
        .firstWhere((s) => articleKind(s) == ArticleKind.recipes)
        .lines);
    expect(rufescens.preface, ['Знайдено перевірені рецепти для цього виду.']);
    expect(rufescens.recipes, isNotEmpty);
  });

  test('Сезон — за місяцями: «Весна» без зимового опенька; отруйні — без сезону', () {
    expect(catalog.byId('flammulina_velutipes')!.seasons, ['autumn', 'winter']);
    final spring = filterCatalog(catalog.species, seasons: {'spring'});
    expect(spring.map((s) => s.id), isNot(contains('flammulina_velutipes')));
    expect(spring.every((s) => s.months.isEmpty || s.months.any([3, 4, 5].contains)), isTrue);
    for (final p in catalog.species.where((s) => s.poisonous)) {
      expect(p.seasons, isEmpty, reason: p.id);
      expect(p.inSeason(clock.now().month), isFalse, reason: p.id);
    }
    expect(filterCatalog(catalog.species, seasons: {'summer', 'autumn'}).any((s) => s.poisonous), isFalse);
  });

  test('Двійник у довіднику: народні назви, скорочена латина, синоніми', () {
    expect(findByName(catalog, 'Сатанинський гриб (Боровик чортів)')?.id, 'rubroboletus_satanas');
    expect(findByName(catalog, 'Сироїжка їстівна (R. vesca)')?.id, 'russula_vesca');
    expect(findByName(catalog, 'Скрипиця (L. vellereus)')?.id, 'lactarius_vellereus');
    expect(findByName(catalog, 'Небезпечний двійник (Inocybe patouillardii / Entoloma lividum)')?.id, 'inocybe_erubescens');
    expect(findByName(catalog, 'Галерина облямована')?.id, 'galerina_marginata');
    // Фото двійників CC0 / суспільне надбання (рішення PO 2026-11-17): тепер у довіднику.
    expect(findByName(catalog, 'Гірчак (жовчний гриб)')?.id, 'tylopilus_felleus');
    expect(findByName(catalog, 'Хрящ-молочник пухнастий')?.id, 'lactarius_pubescens');
    expect(findByName(catalog, 'Гіродон сизуватий')?.id, 'gyrodon_lividus');
  });

  test('Кожна картка-перевертень: двійник знайдений з фото — або його справді немає в довіднику', () {
    const notInCatalog = {'Неїстівний / перестиглий'}; // не вид — «перестиглий дощовик»
    for (final sp in catalog.species) {
      final s = descSections(sp.description).where((s) => articleKind(s) == ArticleKind.twins).firstOrNull;
      final head = s?.lines.firstWhere((l) => l.contains('\t'), orElse: () => '');
      if (head == null || head.isEmpty) continue;
      final cells = head.split(RegExp(r'\t+')).map((c) => c.trim()).toList();
      if (cells.length != 3) continue;
      final twin = findByName(catalog, cells[2]);
      expect(twin != null || notInCatalog.contains(cells[2]), isTrue, reason: '${sp.id}: «${cells[2]}»');
      if (twin != null) expect(twin.photos, isNotEmpty, reason: twin.id);
    }
  });

  testWidgets('Двійника немає в довіднику — зворот із назвою і відмінностями, без порожньої заглушки', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    // У дощовика двійник — «Неїстівний / перестиглий» (не вид довідника).
    await tester.pumpWidget(host(CatalogArticle(species: catalog.byId('lycoperdon_perlatum')!)));
    await tester.pumpAndSettle();
    final card = find.byKey(const ValueKey('flip-card'));
    await tester.ensureVisible(card);
    await tester.tap(card);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('flip-no-photo')), findsOneWidget);
    expect(find.text('Фото поки немає'), findsOneWidget);
  });

  test('«Зараз сезон»: відбір за місяцем', () {
    final nov = filterCatalog(catalog.species, inSeasonMonth: 11);
    expect(nov.map((s) => s.id), contains('flammulina_velutipes'));
    expect(nov.every((s) => s.months.contains(11)), isTrue);
    expect(nov.length, lessThan(catalog.species.length));
  });

  test('Карта областей: 25 областей, Крим у складі України; зони видів — відомі коди', () {
    expect(oblasts.length, 25);
    expect(oblasts.keys, contains('krym'));
    for (final sp in catalog.species) {
      for (final z in sp.zones) {
        expect(oblasts.containsKey(z), isTrue, reason: '${sp.id}: $z');
      }
    }
  });

  test('«У ваших ділянках»: рівень виду сьогодні з результату ділянки', () {
    final hits = speciesInAreas(overview(areas: [areaWithEdulis()]), 'boletus_edulis');
    expect(hits, isNotEmpty);
    expect(hits.first.levelLabel, isNotEmpty);
    expect(speciesInAreas(overview(areas: [areaWithEdulis()]), 'amanita_phalloides'), isEmpty);
  });

  testWidgets('«У ваших ділянках» — картка на сторінці виду', (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [analysisOverviewProvider.overrideWith((ref) => overview(areas: [areaWithEdulis()]))],
      child: const MaterialApp(home: Scaffold(body: CatalogForecastLink(speciesId: 'boletus_edulis'))),
    ));
    await tester.pump();
    expect(find.text('У ваших ділянках сьогодні'), findsOneWidget);
  });
}
