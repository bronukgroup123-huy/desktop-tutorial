import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_client/data/models/me.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/data/repositories/analysis_repository.dart';
import 'package:flutter_client/features/forecast/extended_weather_screen.dart';
import 'data/fake_adapter.dart';
import 'data/me_offline_test.dart' show FakeAuth;

class _NoMe extends MeNotifier {
  @override
  Future<Me?> build() async=>null;
}
Map<String,dynamic> payload()=>{
  'source_label':'Open-Meteo: модельні дані',
  'forest_source_label':'Ліс: дані карти',
  'as_of':'2026-12-28T10:00:00Z',
  'grid_size':5,
  'metrics':[{'title':'Опади за 30 днів','label':'120 мм'}],
  'history':[{'date':'2026-12-27','temp_min':-1,'temp_max':5,'rain':4}],
  'layers':[for(final key in ['rain','soil','forest']) {'key':key,'title':key,
    'geojson':{'type':'FeatureCollection','features':[for(var i=0;i<25;i++) {
      'properties':{'index':i,'label':'$key $i','color':'#164E63'},
    }]}}],
};

Widget harness(AnalysisRepository repo,{Object? session='token',double font=1})=>ProviderScope(overrides:[
  authRepositoryProvider.overrideWithValue(FakeAuth('a')),
  analysisRepositoryProvider.overrideWithValue(repo),
  meProvider.overrideWith(_NoMe.new),
],child:MaterialApp(home:MediaQuery(data:MediaQueryData(textScaler:TextScaler.linear(font)),
  child:ExtendedWeatherScreen(areaId:'area-a',session:session))));

void main(){
  testWidgets('5x5 maps switch locally, server labels, small screen large text',(tester)async{
    await tester.binding.setSurfaceSize(const Size(320,568));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    final (api,adapter)=makeClient((_)=>FakeResponse(200,{'data':payload()}));
    await tester.pumpWidget(harness(AnalysisRepository(api),font:2));
    await tester.pumpAndSettle();
    expect(find.text('120 мм'),findsOneWidget);
    await tester.scrollUntilVisible(find.text('soil'),120);
    await Scrollable.ensureVisible(tester.element(find.widgetWithText(ChoiceChip,'soil')),alignment:0.3);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip,'soil'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Клітинка 1: soil 0'),100);
    expect(find.text('Клітинка 1: soil 0'),findsOneWidget);
    expect(adapter.requests.single.path,'/v1-analysis/areas/area-a/extended-weather');
    expect(tester.takeException(),isNull);
  });
  testWidgets('old session cannot request or display advanced weather',(tester)async{
    final (api,adapter)=makeClient((_)=>FakeResponse(200,{'data':payload()}));
    await tester.pumpWidget(harness(AnalysisRepository(api),session:'old-session'));
    await tester.pumpAndSettle();
    expect(find.text('Доступ змінився. Поверніться до прогнозу.'),findsOneWidget);
    expect(adapter.requests,isEmpty);
  });
}
