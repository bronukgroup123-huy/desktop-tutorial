import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_client/data/models/me.dart';
import 'package:flutter_client/data/providers.dart';
import 'package:flutter_client/data/repositories/guardian_repository.dart';
import 'package:flutter_client/features/safety/hike/hike_archive_screen.dart';
import 'data/fake_adapter.dart';
import 'data/me_offline_test.dart' show FakeAuth;

class _NoMe extends MeNotifier {
  @override
  Future<Me?> build() async=>null;
}
const _xml='<?xml version="1.0"?><gpx version="1.1"></gpx>';
const _name='mushroom-radar-2026-12-28-1000.gpx';
Map<String,dynamic> item(String id,bool track)=>{'id':id,'started_at':'2026-12-28T09:00:00Z','closed_at':'2026-12-28T10:00:00Z','walked_m':1000,'has_track':track};
Widget harness(GuardianRepository repo,GpxSaver save,{Object? session='token',double font=1})=>ProviderScope(overrides:[
  authRepositoryProvider.overrideWithValue(FakeAuth('a')),
  guardianRepositoryProvider.overrideWithValue(repo),
  meProvider.overrideWith(_NoMe.new),
  gpxSaverProvider.overrideWithValue(save),
],child:MaterialApp(home:MediaQuery(data:MediaQueryData(textScaler:TextScaler.linear(font)),
  child:HikeArchiveScreen(session:session))));

void main(){
  testWidgets('only explicit save opens file chooser, exact GPX, small screen',(tester)async{
    await tester.binding.setSurfaceSize(const Size(320,568));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    var saved=0;
    final (api,adapter)=makeClient((r)=>FakeResponse(200,{'data':r.path.endsWith('/gpx')?
      {'filename':_name,'gpx':_xml,'point_count':1,'omitted_points':0}:
      {'items':[item('a',true),item('b',false)],'next_cursor':null}}));
    await tester.pumpWidget(harness(GuardianRepository(api),(name,bytes)async{
      expect(name,_name);expect(utf8.decode(bytes),_xml);saved++;return true;
    },font:2));
    await tester.pumpAndSettle();
    expect(saved,0);
    final b=find.byKey(const ValueKey('save-gpx-a'));
    await tester.scrollUntilVisible(b,100);
    await Scrollable.ensureVisible(tester.element(b),alignment:0.4);
    await tester.pumpAndSettle();
    await tester.tap(b);
    await tester.pumpAndSettle();
    expect(find.text('Зберегти GPX?'),findsOneWidget);
    await tester.tap(find.text('Обрати місце'));
    await tester.pumpAndSettle();
    expect(saved,1);
    expect(adapter.requests.last.path,'/v1-guardian/archive/a/gpx');
    expect(find.text('GPX збережено.'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
  testWidgets('previous session hides data and does not request archive',(tester)async{
    final (api,adapter)=makeClient((_)=>FakeResponse(200,{'data':{'items':[],'next_cursor':null}}));
    await tester.pumpWidget(harness(GuardianRepository(api),(a,b)async=>false,session:'other'));
    await tester.pumpAndSettle();
    expect(find.text('Доступ змінився. Поверніться до безпеки.'),findsOneWidget);
    expect(adapter.requests,isEmpty);
  });
  testWidgets('invalid server filename does not reach native saver',(tester)async{
    var saved=0;
    final (api,_)=makeClient((r)=>FakeResponse(200,{'data':r.path.endsWith('/gpx')?
      {'filename':'not-a-gpx.txt','gpx':_xml,'point_count':1,'omitted_points':0}:
      {'items':[item('a',true)],'next_cursor':null}}));
    await tester.pumpWidget(harness(GuardianRepository(api),(name,bytes)async{saved++;return true;}));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('save-gpx-a')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Обрати місце'));
    await tester.pumpAndSettle();
    expect(saved,0);
  });
}
