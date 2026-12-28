import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_client/data/models/me.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/data/repositories/regions_repository.dart';
import 'package:flutter_client/features/map/map_screen.dart';
import 'package:flutter_client/features/map/ukraine_overview_screen.dart';
import 'data/fake_adapter.dart';
import 'data/me_offline_test.dart' show FakeAuth;
import 'data/models_test.dart' show meJson;
import 'support/memory_store.dart';

Me profile({bool pro = true}) => Me.fromJson({
  ...meJson(region: {'id': 1, 'slug': 'lvivska', 'name': 'Львівська'}),
  'is_guest': false,
  'is_pro': pro,
  'features': pro ? ['second_region', 'map_all_ukraine'] : [],
});

class _Me extends MeNotifier {
  _Me(this.initial);
  final Me initial;
  @override
  Future<Me?> build() async => initial;
  void expire() => state = AsyncData(profile(pro: false));
}

const geom = {
  'type': 'Polygon',
  'coordinates': [
    [
      [24, 49],
      [25, 49],
      [25, 50],
      [24, 50],
      [24, 49],
    ],
  ],
};
Map<String, dynamic> payload() => {
  'bbox': [22, 44, 40, 52],
  'source_label': 'Дані меж',
  'regions': [
    {'id': 1, 'slug': 'lvivska', 'name': 'Львівська', 'geometry': geom},
    {'id': 2, 'slug': 'krym', 'name': 'АР Крим', 'geometry': geom},
  ],
};

void main() {
  testWidgets(
    'country mode replaces region providers, not a hidden map overlay',
    (tester) async {
      final me = _Me(profile());
      final (api, adapter) = makeClient(
        (r) => FakeResponse(200, {'data': payload()}),
      );
      final store = MemoryStore();
      var regionCalls = 0;
      final container = ProviderContainer(
        overrides: [
          meProvider.overrideWith(() => me),
          authRepositoryProvider.overrideWithValue(FakeAuth('a')),
          regionsRepositoryProvider.overrideWithValue(
            RegionsRepository(api, store),
          ),
          regionGeometryProvider('lvivska').overrideWith((_) async {
            regionCalls++;
            throw StateError('fixture region');
          }),
        ],
      );
      addTearDown(container.dispose);
      final mode = ukraineOverviewModeProvider(me.initial.id);
      final keep = container.listen(mode, (_, __) {});
      addTearDown(keep.close);
      container.read(mode.notifier).state = 'token';
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: MapScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('ukraine-boundaries-canvas')),
        findsOneWidget,
      );
      expect(regionCalls, 0);
      expect(adapter.requests.single.path, '/v1-regions/geometry');
      expect(adapter.requests.single.queryParameters, {
        'all': 'true',
        'level': 'low',
      });
      expect(store.data, isEmpty);
      expect(find.text('Тук-тук'), findsNothing);
      me.expire();
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('ukraine-boundaries-canvas')),
        findsNothing,
      );
      expect(
        find.text('Доступ змінився. Поверніться до своєї області.'),
        findsOneWidget,
      );
      await tester.tap(find.text('До області'));
      await tester.pumpAndSettle();
      expect(regionCalls, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'small screen, large text, accessible names and no file downloads',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 568));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final (api, adapter) = makeClient(
        (_) => FakeResponse(200, {'data': payload()}),
      );
      var exits = 0;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            meProvider.overrideWith(() => _Me(profile())),
            authRepositoryProvider.overrideWithValue(FakeAuth('a')),
            regionsRepositoryProvider.overrideWithValue(
              RegionsRepository(api, MemoryStore()),
            ),
          ],
          child: MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(2)),
              child: UkraineOverviewScreen(
                session: 'token',
                onExit: () => exits++,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final tile = find.text('Адміністративні одиниці (2)');
      await tester.scrollUntilVisible(tile, 100);
      await Scrollable.ensureVisible(tester.element(tile), alignment: 0.3);
      await tester.pumpAndSettle();
      await tester.tap(tile);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('АР Крим'), 100);
      expect(find.text('АР Крим'), findsOneWidget);
      expect(adapter.requests.length, 1);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('До своєї області'));
      expect(exits, 1);
    },
  );
  testWidgets('previous account session cannot request country overview', (
    tester,
  ) async {
    final (api, adapter) = makeClient(
      (_) => FakeResponse(200, {'data': payload()}),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          meProvider.overrideWith(() => _Me(profile())),
          authRepositoryProvider.overrideWithValue(FakeAuth('a')),
          regionsRepositoryProvider.overrideWithValue(
            RegionsRepository(api, MemoryStore()),
          ),
        ],
        child: MaterialApp(
          home: UkraineOverviewScreen(session: 'old', onExit: () {}),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(adapter.requests, isEmpty);
    expect(
      find.byKey(const ValueKey('ukraine-boundaries-canvas')),
      findsNothing,
    );
  });
}
