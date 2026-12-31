import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/api/api_exception.dart';
import '../../../data/api/session_identity.dart';
import '../../../data/models/guardian.dart';
import '../../../data/providers.dart';
import '../../pro/pro_screen.dart';

typedef GpxSaver = Future<bool> Function(String filename,Uint8List data);
final gpxSaverProvider=Provider<GpxSaver>((_)=> (filename,data) async =>
  await const MethodChannel('mushroomradar/gpx').invokeMethod<bool>('save',{'filename':filename,'data':data})??false);

class HikeArchiveScreen extends ConsumerStatefulWidget {
  const HikeArchiveScreen({super.key,required this.session});
  final Object? session;
  @override
  ConsumerState<HikeArchiveScreen> createState()=>_HikeArchiveScreenState();
}

class _HikeArchiveScreenState extends ConsumerState<HikeArchiveScreen> {
  List<HikeArchiveItem> _items=[];
  Map<String,dynamic>? _cursor;
  String? _error;
  bool _loading=true,_saving=false;

  bool get _sameSession=>widget.session!=null &&
      widget.session==sessionKey(ref.read(authRepositoryProvider).accessToken);

  @override
  void initState(){
    super.initState();
    Future.microtask(()=>_load());
  }

  Future<void> _load({bool more=false,bool userInitiated=false})async{
    if(!mounted||!_sameSession)return;
    final cursor=more?_cursor:null;
    if(more&&cursor==null)return;
    setState((){_loading=true;_error=null;if(!more){_items=[];_cursor=null;}});
    try{
      final page=await ref.read(guardianRepositoryProvider).archive(cursor:cursor);
      if(!mounted||!_sameSession)return;
      setState((){_items=[..._items,...page.items];_cursor=page.nextCursor;});
    }on ApiException catch(e){
      if(!mounted||!_sameSession)return;
      setState(()=>_error=e.userMessage);
      if(userInitiated&&e.code=='pro_required')showProHint(context,e.userMessage);
    }catch(_){
      if(mounted&&_sameSession)setState(()=>_error='Не вдалося завантажити архів.');
    }finally{
      if(mounted)setState(()=>_loading=false);
    }
  }

  Future<void> _save(HikeArchiveItem item)async{
    if(_saving||!_sameSession)return;
    final yes=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(
      title:const Text('Зберегти GPX?'),
      content:const Text('Файл містить точні координати вашого маршруту. Оберіть місце, якому довіряєте. Неточні GPS-точки пропускаються.'),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Скасувати')),
        FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Обрати місце')),
      ],
    ));
    if(yes!=true||!mounted||!_sameSession)return;
    setState(()=>_saving=true);
    try{
      final file=await ref.read(guardianRepositoryProvider).gpx(item.id);
      if(!mounted||!_sameSession)return;
      final data=Uint8List.fromList(utf8.encode(file.gpx));
      if(!RegExp(r'^mushroom-radar-\d{4}-\d{2}-\d{2}-\d{4}\.gpx$').hasMatch(file.filename)||data.isEmpty||data.length>4*1024*1024){
        throw const FormatException('invalid gpx');
      }
      final saved=await ref.read(gpxSaverProvider)(file.filename,data);
      if(!mounted||!_sameSession)return;
      if(saved)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('GPX збережено.')));
    }on ApiException catch(e){
      if(!mounted||!_sameSession)return;
      if(e.code=='pro_required'){showProHint(context,e.userMessage);return;}
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.userMessage)));
    }catch(_){
      if(mounted&&_sameSession)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Не вдалося зберегти GPX. Спробуйте ще раз.')));
    }finally{
      if(mounted)setState(()=>_saving=false);
    }
  }

  String _date(DateTime value){
    final d=value.toLocal();
    String pad(int n)=>n.toString().padLeft(2,'0');
    return '${pad(d.day)}.${pad(d.month)}.${d.year} · ${pad(d.hour)}:${pad(d.minute)}';
  }

  @override
  Widget build(BuildContext context){
    ref.watch(authStateProvider);
    final me=ref.watch(meProvider).valueOrNull;
    final allowed=_sameSession&&(me==null||me.fromCache||me.features.contains('gpx_tracks'));
    return Scaffold(appBar:AppBar(title:const Text('Архів походів')),body:!allowed
      ?const Center(child:Text('Доступ змінився. Поверніться до безпеки.')):
      ListView(padding:const EdgeInsets.all(16),children:[
        const Text('Завершені походи за останні 30 днів. GPX доступний власнику з чинним Pro. Якщо Pro закінчився, доступ одразу закривається, а трек зберігається ще до 7 днів після закінчення Pro (не довше 30 днів після походу). Якщо Pro не було, трек зберігається до 24 годин після походу.'),
        const SizedBox(height:12),
        if(_loading||_saving)const LinearProgressIndicator(),
        if(_error!=null)Text(_error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
        if(!_loading&&_items.isEmpty&&_error==null)const Text('У вас ще немає завершених походів за цей період.'),
        for(final item in _items) Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(
          crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            Text('Похід · ${_date(item.closedAt)}',style:Theme.of(context).textTheme.titleMedium),
            Text('Початок: ${_date(item.startedAt)}'),
            if(item.walkedM!=null)Text('Пройдено: ${(item.walkedM!/1000).toStringAsFixed(1)} км'),
            if(!item.hasTrack)const Text('Збереженого точного треку немає.'),
            if(item.hasTrack)FilledButton.icon(key:ValueKey('save-gpx-${item.id}'),
              onPressed:_saving||_loading?null:()=>_save(item),icon:const Icon(Icons.download_outlined),label:const Text('Зберегти GPX')),
          ],
        ))),
        if(_cursor!=null)OutlinedButton(onPressed:_loading||_saving?null:()=>_load(more:true,userInitiated:true),child:const Text('Показати ще')),
        TextButton(onPressed:_loading||_saving?null:()=>_load(userInitiated:true),child:const Text('Оновити архів')),
      ]));
  }
}
