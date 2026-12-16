import 'package:flutter/material.dart';
import 'package:flutter_client/data/models/quiz.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/features/profile/cabin_certificate.dart';
import 'package:flutter_client/features/profile/profile_cabin.dart';
import 'package:flutter_client/features/profile/trophy_cabinet.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'support/memory_store.dart';

/// Сертифікат знавця грибів у рамці на стіні хатинки (PO 2026-12-14).

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  final date = DateTime(2026, 12, 14);

  Widget scene({required bool hidden, required bool backWall, bool reduce = false}) => MediaQuery(
        data: MediaQueryData(size: const Size(412, 900), disableAnimations: reduce),
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: SizedBox(
                width: 412,
                child: CabinScene(
                  cabinetHidden: hidden,
                  cabinetBackWall: backWall,
                  clock: () => DateTime(2026, 12, 14, 12),
                  cabinet: const SizedBox(key: ValueKey('cabinet'), width: double.infinity, height: 300),
                  entries: const [],
                  wallCertificate: CabinCertificate(name: 'Олена', date: date),
                ),
              ),
            ),
          ),
        ),
      );

  test('дата українською', () {
    expect(certificateDate(DateTime(2026, 12, 14)), '14 грудня 2026');
    expect(certificateDate(DateTime(2027, 3, 1)), '1 березня 2027');
  });

  test('довге ім\'я — на два-три рядки, коротке — в один', () {
    expect(certificateNameLines('Олена Коваль'), 'Олена Коваль');
    expect(certificateNameLines('Олександра Костянтинівна'), 'Олександра\nКостянтинівна');
    expect(certificateNameLines('Ярослав Мирославович-Ковальчук'), 'Ярослав\nМирославович-\nКовальчук');
    expect(certificateNameLines('@gribnyk_lisovyk_2026'), '@gribnyk_\nlisovyk_2026');
    expect(certificateNameLines('Максиміліанович'), 'Максиміліанович', reason: 'одне слово — один рядок, зменшується');
  });

  testWidgets('рамка висить між ліхтарем і полицею; шафа із задньою стінкою її закриває', (tester) async {
    await tester.pumpWidget(scene(hidden: true, backWall: true));
    await tester.pump(const Duration(seconds: 3));
    final frame = find.byKey(const ValueKey('cabin-certificate'));
    expect(frame, findsOneWidget);
    final r = tester.getRect(frame);
    final lantern = tester.getRect(find.byKey(const ValueKey('cabin-lantern')));
    expect(r.left, greaterThan(lantern.right), reason: 'праворуч від ліхтаря');
    expect(r.right, lessThan(412 * 0.82), reason: 'не залазить на полицю з консервацією');
    expect(r.width / r.height, closeTo(kCertFrameAspect, 0.01));
    expect(find.text('Олена'), findsOneWidget);
    expect(find.text('14 грудня 2026'), findsOneWidget);

    await tester.pumpWidget(scene(hidden: false, backWall: false));
    await tester.pump(const Duration(seconds: 3));
    expect(find.byKey(const ValueKey('cabin-certificate')), findsOneWidget, reason: 'крізь шафу без задньої стінки');

    await tester.pumpWidget(scene(hidden: false, backWall: true));
    await tester.pump(const Duration(seconds: 3));
    expect(find.byKey(const ValueKey('cabin-certificate')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('дотик: рамка гойдається, сертифікат відкривається великим, без переходів', (tester) async {
    tester.view.physicalSize = const Size(412, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(scene(hidden: true, backWall: true));
    await tester.pump(const Duration(seconds: 3));
    await tester.tap(find.byKey(const ValueKey('cabin-certificate')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    double swing() => tester.widget<Transform>(find.byKey(const ValueKey('certificate-swing'))).transform.getRotation().entry(0, 1).abs();
    expect(swing(), greaterThan(0.005), reason: 'гойдається на цвяху');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('certificate-dialog')), findsOneWidget);
    expect(find.text('Олена'), findsNWidgets(2));
    expect(tester.getSize(find.byKey(const ValueKey('certificate-zoom'))).width, greaterThan(380), reason: 'майже на всю ширину');
    expect(find.byType(InteractiveViewer), findsOneWidget, reason: 'можна наблизити двома пальцями');
    expect(find.byKey(const ValueKey('certificate-learn')), findsNothing, reason: 'нікуди не переходить');
    await tester.tap(find.byKey(const ValueKey('certificate-close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('certificate-dialog')), findsNothing);
  });

  testWidgets('«зменшити анімацію»: рамка не гойдається, сертифікат усе одно відкривається', (tester) async {
    await tester.pumpWidget(scene(hidden: true, backWall: true, reduce: true));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.hasRunningAnimations, isFalse);
    await tester.tap(find.byKey(const ValueKey('cabin-certificate')));
    await tester.pump();
    expect(tester.widget<Transform>(find.byKey(const ValueKey('certificate-swing'))).transform.getRotation().entry(0, 1).abs(), lessThan(1e-9));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('certificate-dialog')), findsOneWidget);
  });

  testWidgets('перемикач «Сертифікат на стіні»: без сертифіката вимкнений, з ним — знімає й вішає рамку', (tester) async {
    final store = MemoryStore();
    late WidgetRef r;
    var certified = false;
    await tester.pumpWidget(ProviderScope(
      overrides: [localStoreProvider.overrideWithValue(store)],
      child: MaterialApp(
        home: Consumer(builder: (context, ref, _) {
          r = ref;
          return Scaffold(
              body: Center(child: ElevatedButton(onPressed: () => showCabinetSettings(context, certified: certified), child: const Text('open'))));
        }),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final sw = find.byKey(const ValueKey('cabin-certificate-switch'));
    expect(tester.widget<SwitchListTile>(sw).onChanged, isNull, reason: 'ще не отримано');
    expect(find.textContaining('пройдете всі тести'), findsOneWidget);
    Navigator.of(tester.element(sw)).pop();
    await tester.pumpAndSettle();

    certified = true;
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(sw).value, isTrue, reason: 'типово висить');
    await tester.ensureVisible(sw);
    await tester.pumpAndSettle();
    await tester.tap(sw);
    await tester.pumpAndSettle();
    expect(r.read(cabinCertificateProvider), isFalse);
    expect((await store.read(cabinCertificateKey))?.data, false, reason: 'збережено на телефоні');
  });

  test('нагорода за сертифікат із сервера: сума й чи забрано; немає — null', () {
    final o = QuizOverview.fromJson({'modules': [], 'passed_count': 7, 'total': 7, 'certified_at': '2026-12-14T10:00:00Z',
      'certificate_reward': {'amount': 50, 'claimed': false}});
    expect(o.certificateReward, (amount: 50, claimed: false));
    expect(QuizOverview.fromJson({'modules': [], 'certificate_reward': null}).certificateReward, isNull);
  });

  Future<void> openBig(WidgetTester tester, CertificateRewardAction? reward) async {
    tester.view.physicalSize = const Size(412, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (c) => TextButton(onPressed: () => showCertificate(c, name: 'Олена', date: date, reward: reward), child: const Text('open')),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('«Отримати нагороду»: +50 спор один раз — після натискання кнопки більше немає', (tester) async {
    var calls = 0;
    await openBig(tester, CertificateRewardAction(amount: 50, claimed: false, claim: () async {
      calls++;
      return (label: '+50 спор — нагорода за сертифікат знань', amount: 50, balance: 120);
    }));
    expect(find.text('Отримати нагороду · +50 спор'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('certificate-reward')));
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(find.byKey(const ValueKey('certificate-reward')), findsNothing);
    expect(find.text('+50 спор — нагорода за сертифікат знань'), findsOneWidget);
  });

  testWidgets('нагороду вже забрано — лише позначка; без мережі — кнопки немає; помилка — можна ще раз', (tester) async {
    await openBig(tester, CertificateRewardAction(amount: 50, claimed: true, claim: () async => fail('не викликається')));
    expect(find.byKey(const ValueKey('certificate-reward')), findsNothing);
    expect(find.text('Нагороду отримано'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('certificate-close')));
    await tester.pumpAndSettle();

    await openBig(tester, null);
    expect(find.byKey(const ValueKey('certificate-reward')), findsNothing);
    expect(find.byKey(const ValueKey('certificate-reward-done')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('certificate-close')));
    await tester.pumpAndSettle();

    await openBig(tester, CertificateRewardAction(amount: 50, claimed: false, claim: () async => throw Exception('offline')));
    await tester.tap(find.byKey(const ValueKey('certificate-reward')));
    await tester.pumpAndSettle();
    expect(find.text('Не вдалося — спробуйте ще раз'), findsOneWidget);
    expect(find.byKey(const ValueKey('certificate-reward')), findsOneWidget);
  });
}
