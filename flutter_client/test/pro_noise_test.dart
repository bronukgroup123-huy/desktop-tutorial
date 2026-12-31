// Pro не нав'язується (рішення власника 2026-12-31): без Pro немає кнопок, що працюють лише з ним, замок дає
// коротке повідомлення, а повний список — тільки в «Профіль → Підписка Pro».
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:flutter_client/data/local/account_store.dart';
import 'package:flutter_client/data/models/me.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/features/forecast/forecast_screen.dart';
import 'package:flutter_client/features/map/map_screen.dart';
import 'package:flutter_client/features/pro/pro_screen.dart';
import 'package:flutter_client/features/profile/profile_screen.dart';
import 'package:flutter_client/features/profile/settings_screen.dart';
import 'package:flutter_client/features/safety/safety_device.dart';
import 'package:flutter_client/features/safety/safety_screen.dart';

import 'forecast_test.dart' show areaJson, overview;
import 'pro_route_fixture.dart';
import 'profile_test.dart' show FakeMe, registered;
import 'safety_test.dart' show FakeDevice;
import 'support/account.dart';
import 'support/memory_store.dart';

const _all = ['compare_areas', 'weather_maps', 'map_all_ukraine', 'second_region', 'gpx_tracks', 'analysis_pro'];
const _extra = {'id': 2, 'slug': 'kyivska', 'name': 'Київська область'};

Me _me({bool pro = false, bool extra = false}) => Me.fromJson({
      ...registered(),
      'is_pro': pro,
      'features': pro ? _all : <String>[],
      if (extra) 'extra_region': _extra,
      if (extra) 'extra_region_active': pro,
    });

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  Future<FakeMe> pump(WidgetTester tester, Widget home, Me me, {List<Override> overrides = const [], double height = 2400}) async {
    tester.view.physicalSize = Size(1080, height);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    final fake = FakeMe(me);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        meProvider.overrideWith(() => fake),
        localStoreProvider.overrideWithValue(MemoryStore()),
        accountOwnerProvider.overrideWith(TestOwner.new),
        ...overrides,
      ],
      child: withProRoute(home),
    ));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    return fake;
  }

  Finder key(String k) => find.byKey(ValueKey(k), skipOffstage: false);

  testWidgets('«Прогноз»: кнопки Pro з\'являються одразу після купівлі й зникають після закінчення', (tester) async {
    final fake = await pump(tester, const ForecastScreen(), _me(), overrides: [
      analysisOverviewProvider.overrideWith((ref) => overview(areas: [areaJson()])),
    ]);
    expect([key('forecast-compare').evaluate().length, key('forecast-extended-weather').evaluate().length], [0, 0]);
    fake.replace(_me(pro: true));
    await tester.pump();
    expect([key('forecast-compare').evaluate().length, key('forecast-extended-weather').evaluate().length], [1, 1]);
    fake.replace(_me());
    await tester.pump();
    expect([key('forecast-compare').evaluate().length, key('forecast-extended-weather').evaluate().length], [0, 0]);
  });

  testWidgets('«Карта»: без Pro смуги немає; була друга область — лишається замок із коротким повідомленням', (tester) async {
    final fake = await pump(tester, const MapScreen(), _me(), overrides: [
      regionGeometryProvider('zhytomyrska').overrideWith((_) async => throw StateError('без карти')),
    ]);
    expect(find.byType(AppBar), findsNothing);
    fake.replace(_me(pro: true));
    await tester.pump();
    expect(key('open-ukraine-overview'), findsOneWidget);
    expect(find.byTooltip('Обрати додаткову область'), findsOneWidget);
    fake.replace(_me(extra: true));
    await tester.pump();
    expect(key('open-ukraine-overview'), findsNothing);
    expect(find.byTooltip('Обрати додаткову область'), findsNothing);
    await tester.tap(find.byIcon(Icons.lock_outline));
    await tester.pumpAndSettle();
    expect(find.textContaining('Друга область — у Pro'), findsOneWidget);
    expect(key('pro-route'), findsNothing);
  });

  testWidgets('«Безпека»: архів походів — лише з Pro', (tester) async {
    final fake = await pump(tester, const SafetyScreen(), _me(), height: 9000, overrides: [safetyDeviceProvider.overrideWithValue(FakeDevice())]);
    expect(key('zone-hike'), findsOneWidget); // розділ побудовано повністю, архіву в ньому немає
    expect(key('open-hike-archive'), findsNothing);
    fake.replace(_me(pro: true));
    await tester.pump();
    expect(key('open-hike-archive'), findsOneWidget);
  });

  testWidgets('«Безпека»: однаковий профіль не перебудовує список; права Pro залишаються живими', (tester) async {
    final fake = await pump(tester, const SafetyScreen(), _me(), height: 9000,
        overrides: [safetyDeviceProvider.overrideWithValue(FakeDevice())]);
    final list = key('safety-list');
    var previous = tester.widget(list);
    var rebuilds = 0;
    for (var i = 0; i < 3; i++) {
      fake.replace(_me());
      await tester.pump();
      final current = tester.widget(list);
      if (!identical(previous, current)) rebuilds++;
      previous = current;
    }
    expect(rebuilds, 0, reason: 'для архіву походів потрібне лише його право і акаунт');
    fake.replace(_me(pro: true));
    await tester.pump();
    expect(key('open-hike-archive'), findsOneWidget);
    fake.replace(_me());
    await tester.pump();
    expect(key('open-hike-archive'), findsNothing);
    previous = tester.widget(list);
    fake.replace(Me.fromJson({...registered(), 'id': 'another-account'}));
    await tester.pump();
    expect(tester.widget(list), isNot(same(previous)));
  });

  testWidgets('«Профіль»: одна кнопка «Підписка Pro» веде до списку; після купівлі зникає', (tester) async {
    final fake = await pump(tester, const ProfileScreen(), _me());
    expect(find.text('Підписка Pro', skipOffstage: false), findsOneWidget);
    expect(find.text('Переглянути можливості', skipOffstage: false), findsNothing);
    await tester.tap(key('profile-pro'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(key('pro-route'), findsOneWidget);
    fake.replace(_me(pro: true));
    await tester.pump();
    expect(key('profile-pro'), findsNothing);
  });

  testWidgets('«Налаштування»: рядок «Підписка Pro» є й з чинним Pro — строк, відновлення, скасування', (tester) async {
    await pump(tester, const ProfileSettingsScreen(), _me(pro: true));
    await tester.scrollUntilVisible(find.text('Підписка Pro'), 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('Підписка Pro'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(key('pro-route'), findsOneWidget);
  });

  group('Коротке повідомлення', () {
    late BuildContext home;
    late GoRouter router;
    Future<void> start(WidgetTester tester) async {
      router = GoRouter(routes: [
        GoRoute(path: '/', builder: (c, _) {
          home = c;
          return const Scaffold(body: Text('home'));
        }),
        GoRoute(path: '/other', builder: (_, _) => const Scaffold(body: Text('other'))),
        GoRoute(path: '/pro', builder: (_, _) => const Scaffold(body: Text('Pro'))),
      ]);
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    }

    testWidgets('зникає саме й нічого не відкриває', (tester) async {
      await start(tester);
      showProHint(home, 'Доступно в Pro');
      await tester.pumpAndSettle();
      expect(find.text('Доступно в Pro'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.text('Доступно в Pro'), findsNothing);
      expect(find.text('home'), findsOneWidget);
    });

    testWidgets('«Докладніше» працює, навіть якщо людина вже перейшла на інший екран', (tester) async {
      await start(tester);
      showProHint(home, 'Доступно в Pro');
      await tester.pumpAndSettle();
      router.go('/other');
      await tester.pumpAndSettle();
      expect(find.text('other'), findsOneWidget);
      await tester.tap(find.text('Докладніше'));
      await tester.pumpAndSettle();
      expect(find.text('Pro'), findsOneWidget);
    });

    testWidgets('пізня відповідь не з\'являється поверх SOS', (tester) async {
      await start(tester);
      showDialog<void>(context: home, builder: (_) => const AlertDialog(title: Text('SOS')));
      await tester.pumpAndSettle();
      showProHint(home, 'Доступно в Pro');
      await tester.pumpAndSettle();
      expect(find.text('Доступно в Pro'), findsNothing);
    });
  });
}
