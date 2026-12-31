import 'package:flutter/material.dart';
import 'package:flutter_client/data/api/api_exception.dart';
import 'package:flutter_client/data/models/me.dart';
import 'package:flutter_client/data/models/region.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/features/auth/terms_screen.dart';
import 'package:flutter_client/features/forecast/forecast_screen.dart';
import 'package:flutter_client/features/map/map_screen.dart';
import 'package:flutter_client/features/map/region_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'data/models_test.dart' show meJson;

/// Вибір області на вкладці «Карта» (ADR-016 §16.4, PO 2026-12-06).
class _Me extends MeNotifier {
  _Me(this.me, {this.fail});
  final Me me;
  final ApiException? fail;
  final calls = <String>[];

  @override
  Future<Me?> build() async => me;

  @override
  Future<void> chooseRegion(String slug) async {
    calls.add('region:$slug');
    if (fail != null) throw fail!;
  }

  @override
  Future<void> chooseExtraRegion(String slug) async {
    calls.add('extra:$slug');
    if (fail != null) throw fail!;
  }

  @override
  Future<void> acceptTerms() async => calls.add('terms');
}

const _regions = [
  RegionSummary(id: 1, name: 'Житомирська область', slug: 'zhytomyrska'),
  RegionSummary(id: 2, name: 'Київська область', slug: 'kyivska'),
  RegionSummary(id: 3, name: 'Волинська область', slug: 'volynska'),
];

Future<_Me> _pump(WidgetTester tester, Widget child, {Me? me, ApiException? fail}) async {
  final fake = _Me(me ?? Me.fromJson(meJson()), fail: fail);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      meProvider.overrideWith(() => fake),
      regionsProvider.overrideWith((ref) async => _regions),
    ],
    child: MaterialApp(home: child),
  ));
  await tester.pumpAndSettle();
  return fake;
}

void main() {
  testWidgets('без області вкладка «Карта» показує вибір області, а не завантаження', (tester) async {
    await _pump(tester, const MapScreen());
    expect(find.byType(RegionPicker), findsOneWidget);
    expect(find.text('Оберіть свою область'), findsOneWidget);
    expect(find.textContaining('Завантажити'), findsNothing);
    // Чітко: одна область, дві — у Pro.
    expect(find.textContaining('лише одна область'), findsOneWidget);
    expect(find.textContaining('Дві області — у Pro'), findsOneWidget, reason: 'друга область реалізована окремим етапом');
    // До першого завантаження карти область можна змінити; після — один раз за добу (ADR-016 §16.4.5).
    expect(find.textContaining('Поки офлайн карту не завантажено, область можна змінити'), findsOneWidget);
    expect(find.textContaining('один раз протягом доби'), findsOneWidget);
  });

  testWidgets('пошук, вибір і підтвердження → сервер отримує лише slug', (tester) async {
    final fake = await _pump(tester, const MapScreen());
    final choose = find.byKey(const ValueKey('region-choose'));
    expect(tester.widget<FilledButton>(choose).onPressed, isNull, reason: 'без вибору кнопка неактивна');

    await tester.enterText(find.byKey(const ValueKey('region-search')), 'жит');
    await tester.pump();
    expect(find.text('Київська область'), findsNothing);
    await tester.tap(find.text('Житомирська область'));
    await tester.pump();
    expect(find.text('Обрати «Житомирська область»'), findsOneWidget);

    await tester.tap(choose);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('region-confirm')), findsOneWidget);
    expect(fake.calls, isEmpty, reason: 'до підтвердження нічого не відправляємо');
    await tester.tap(find.byKey(const ValueKey('region-confirm-ok')));
    await tester.pumpAndSettle();
    expect(fake.calls, ['region:zhytomyrska']);
  });

  testWidgets('rapid repeated tap opens a single region confirmation', (tester) async {
    final fake = await _pump(tester, const MapScreen());
    await tester.tap(find.text('Київська область'));
    await tester.pump();
    final button = tester.widget<FilledButton>(find.byKey(const ValueKey('region-choose')));
    // Deliver two taps before the next frame can disable the original control.
    button.onPressed!();
    button.onPressed!();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('region-confirm'), skipOffstage: false), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('region-confirm-ok')));
    await tester.pumpAndSettle();
    expect(fake.calls, ['region:kyivska']);
    expect(find.byKey(const ValueKey('region-confirm'), skipOffstage: false), findsNothing);
  });

  testWidgets('«Назад» у підтвердженні — нічого не зберігається', (tester) async {
    final fake = await _pump(tester, const MapScreen());
    await tester.tap(find.text('Київська область'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('region-choose')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Назад'));
    await tester.pumpAndSettle();
    expect(fake.calls, isEmpty);
  });

  testWidgets('відмова сервера — показуємо його пояснення', (tester) async {
    await _pump(
      tester,
      const MapScreen(),
      fail: const ApiException(statusCode: 403, code: 'region_change_not_allowed', serverMessage: 'Область уже обрано'),
    );
    await tester.tap(find.text('Київська область'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('region-choose')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('region-confirm-ok')));
    await tester.pump();
    expect(find.text('Область уже обрано'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('зміна області не пропонує ту саму', (tester) async {
    await _pump(tester, const ChangeRegionScreen(currentSlug: 'kyivska'));
    expect(find.text('Змінити область'), findsOneWidget);
    expect(find.text('Київська область'), findsNothing);
    expect(find.text('Житомирська область'), findsOneWidget);
  });

  testWidgets('додаткову область обираємо окремим запитом, не змінюючи основну', (tester) async {
    final fake = await _pump(tester, const Scaffold(body: RegionPicker(currentSlug:'kyivska', extra:true)));
    expect(find.text('Київська область'), findsNothing);
    await tester.tap(find.text('Житомирська область'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('region-choose')));
    await tester.pumpAndSettle();
    expect(find.textContaining('лише через підтримку'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('region-confirm-ok')));
    await tester.pumpAndSettle();
    expect(fake.calls, ['extra:zhytomyrska']);
  });

  test('map selection is scoped to the account and falls back on expiry', () async {
    final json = meJson(region: {'id':2,'slug':'kyivska','name':'Київська'})
      ..['is_guest'] = false
      ..['is_pro'] = true
      ..['extra_region'] = {'id':1,'slug':'zhytomyrska','name':'Житомирська'}
      ..['extra_region_active'] = true
      ..['features'] = ['second_region'];
    final original = Me.fromJson(json);
    final fake = _Me(original);
    final c = ProviderContainer(overrides: [meProvider.overrideWith(() => fake)]);
    addTearDown(c.dispose);
    await c.read(meProvider.future);
    c.read(selectedMapRegionProvider(original.id).notifier).state = 'zhytomyrska';
    expect(c.read(mapRegionProvider)?.slug, 'zhytomyrska');
    fake.replace(Me.fromJson({...json, 'is_pro':false,'extra_region_active':false}));
    expect(c.read(mapRegionProvider)?.slug, 'kyivska');
    fake.replace(Me.fromJson({...json, 'id':'other-account'}));
    expect(c.read(mapRegionProvider)?.slug, 'kyivska');
  });

  testWidgets('«Прогноз» без області веде на карту', (tester) async {
    await _pump(tester, const ForecastScreen());
    expect(find.text('Спочатку оберіть область'), findsOneWidget);
    expect(find.byKey(const ValueKey('forecast-pick-region')), findsOneWidget);
  });

  testWidgets('крок згоди: без галочки далі не пускає, з галочкою — лише згода', (tester) async {
    final fake = await _pump(tester, const TermsScreen(), me: Me.fromJson({
      ...meJson(nextStep: 'accept_terms'),
      'onboarding': {
        'region_done': false, 'terms_done': false, 'terms_version': '2026-11', 'next_step': 'accept_terms',
        'next_step_label': 'Прийміть умови користування та політику конфіденційності',
      },
    }));
    final next = find.byKey(const ValueKey('terms-continue'));
    expect(tester.widget<FilledButton>(next).onPressed, isNull);
    expect(find.byType(RegionPicker), findsNothing, reason: 'область тут більше не обирається');
    await tester.tap(find.byKey(const ValueKey('terms-accept')));
    await tester.pump();
    await tester.tap(next);
    await tester.pump();
    expect(fake.calls, ['terms']);
  });
}
