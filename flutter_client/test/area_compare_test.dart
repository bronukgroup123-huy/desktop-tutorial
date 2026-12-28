import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_client/data/models/analysis.dart';
import 'package:flutter_client/data/models/me.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/data/repositories/analysis_repository.dart';
import 'package:flutter_client/features/forecast/area_compare_screen.dart';
import 'package:latlong2/latlong.dart';
import 'data/analysis_test.dart' show overviewJson;
import 'data/fake_adapter.dart';
import 'data/me_offline_test.dart' show FakeAuth;

const areas = [
  AnalysisArea(id: 'a', center: LatLng(50,30), sizeKm: 5, sizeLabel: '5×5 км'),
  AnalysisArea(id: 'b', slot: 2, center: LatLng(50,30), sizeKm: 5, sizeLabel: '5×5 км'),
];

class _NoMe extends MeNotifier {
  @override
  Future<Me?> build() async => null;
}

void main() {
  testWidgets('comparison server ranking, same request on retry, small screen', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320,568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var count=0;
    final (api,adapter)=makeClient((_) {
      count++;
      if (count==1) return const FakeResponse.offline();
      return const FakeResponse(200, {'data': {
        'date':'2026-12-28','summary_label':'Сервер рекомендує ділянку 2',
        'ranking':[
          {'area_id':'b','title':'Ділянка 2','rank':1,'level_label':'Висока'},
          {'area_id':'a','title':'Ділянка 1','rank':2,'level_label':'Низька'}
        ],
      }});
    });
    await tester.pumpWidget(ProviderScope(overrides: [
      authRepositoryProvider.overrideWithValue(FakeAuth('a')),
      analysisRepositoryProvider.overrideWithValue(AnalysisRepository(api)),
      meProvider.overrideWith(_NoMe.new),
      analysisOverviewProvider.overrideWith((_) async=>AnalysisOverview.fromJson(overviewJson())),
    ], child: const MaterialApp(home: AreaCompareScreen(areas: areas, dates: ['2026-12-28'], session: 'token'))));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Порівняти'),100);
    await tester.tap(find.text('Порівняти'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Повторити'),100);
    await tester.tap(find.text('Повторити'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Сервер рекомендує ділянку 2'),100);
    expect(find.text('Сервер рекомендує ділянку 2'),findsOneWidget);
    expect(adapter.requests.length,2);
    expect(adapter.requests[0].data['request_id'],adapter.requests[1].data['request_id']);
    expect(tester.takeException(),isNull);
  });

  testWidgets('another session cannot see previous account areas', (tester) async {
    await tester.pumpWidget(ProviderScope(overrides: [
      authRepositoryProvider.overrideWithValue(FakeAuth('b')),
    ], child: const MaterialApp(home: AreaCompareScreen(areas: areas, dates: ['2026-12-28'], session: 'other-session'))));
    await tester.pumpAndSettle();
    expect(find.text('Сесію змінено. Поверніться до прогнозу.'),findsOneWidget);
    expect(find.text('Ділянка 1'),findsNothing);
  });
}
