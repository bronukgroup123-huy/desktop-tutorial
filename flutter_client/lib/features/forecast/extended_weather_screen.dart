import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/api/api_exception.dart';
import '../../data/api/session_identity.dart';
import '../../data/models/analysis.dart';
import '../../data/providers.dart';
import '../pro/pro_screen.dart';

class ExtendedWeatherScreen extends ConsumerStatefulWidget {
  const ExtendedWeatherScreen({super.key,required this.areaId,required this.session});
  final String areaId;
  final Object? session;
  @override
  ConsumerState<ExtendedWeatherScreen> createState()=>_ExtendedWeatherScreenState();
}

class _ExtendedWeatherScreenState extends ConsumerState<ExtendedWeatherScreen> {
  ExtendedAreaWeather? _data;
  String? _error;
  bool _busy=true;
  int _layer=0,_cell=0;

  bool get _sameSession => widget.session!=null &&
      widget.session==sessionKey(ref.read(authRepositoryProvider).accessToken);

  @override
  void initState() {
    super.initState();
    Future.microtask(() => _load());
  }
  Future<void> _load({bool userInitiated = false}) async {
    if (!mounted||!_sameSession) return;
    setState((){_busy=true;_error=null;_data=null;});
    try {
      final data=await ref.read(analysisRepositoryProvider).extendedWeather(widget.areaId);
      if (!mounted||!_sameSession) return;
      setState((){_data=data;_layer=0;_cell=0;});
    } on ApiException catch(e) {
      if (!mounted||!_sameSession) return;
      setState(()=>_error=e.userMessage);
      if (userInitiated && e.code=='pro_required') openPro(context,'Розширена погода й карти');
    } catch(_) {
      if (mounted&&_sameSession) setState(()=>_error='Не вдалося завантажити дані.');
    } finally {
      if (mounted) setState(()=>_busy=false);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(authStateProvider);
    final me=ref.watch(meProvider).valueOrNull;
    // A later fresh profile denial hides the result, including if the subscription has expired.
    final allowed=_sameSession&&(me==null||me.fromCache||me.features.contains('weather_maps'));
    final data=allowed?_data:null;
    return Scaffold(
      appBar:AppBar(title:const Text('Погода й карти Pro')),
      body:!allowed?const Center(child:Text('Доступ змінився. Поверніться до прогнозу.')):
        _busy?const Center(child:CircularProgressIndicator()):
        data==null?ListView(padding:const EdgeInsets.all(16),children:[
          Text(_error??'Немає даних. Оновіть аналіз ділянки.'),
          const SizedBox(height:12),
          FilledButton(onPressed:()=>_load(userInitiated:true),child:const Text('Повторити')),
        ]):ListView(
          padding:const EdgeInsets.all(16),
          children:[
            Text(data.sourceLabel,style:Theme.of(context).textTheme.bodySmall),
            Text('Оновлено: ${DateTime.tryParse(data.asOf)?.toLocal().toString().split('.').first??data.asOf}'),
            const SizedBox(height:10),
            for(final metric in data.metrics)
              ListTile(contentPadding:EdgeInsets.zero,title:Text(metric.title),subtitle:Text(metric.label,
                style:Theme.of(context).textTheme.titleMedium)),
            if(data.layers.isNotEmpty)...[
              const Divider(),
              Text('Карта ділянки',style:Theme.of(context).textTheme.titleLarge),
              const Text('Північ ↑ · Торкніться клітинки для деталей.'),
              const SizedBox(height:8),
              Wrap(spacing:8,runSpacing:4,children:[
                for(var i=0;i<data.layers.length;i++)
                  ChoiceChip(label:Text(data.layers[i].title),selected:_layer==i,
                    onSelected:(_)=>setState((){_layer=i;_cell=0;})),
              ]),
              const SizedBox(height:8),
              _WeatherGridView(size:data.gridSize,layer:data.layers[_layer],selected:_cell,
                onSelect:(i)=>setState(()=>_cell=i)),
              const SizedBox(height:8),
              if(data.layers[_layer].cells.any((c)=>c.index==_cell))
                Text('Клітинка ${_cell+1}: ${data.layers[_layer].cells.firstWhere((c)=>c.index==_cell).label}',
                  style:Theme.of(context).textTheme.titleMedium),
              if(data.layers[_layer].legend.isNotEmpty)
                Wrap(spacing:12,runSpacing:4,children:[for(final item in data.layers[_layer].legend)
                  Row(mainAxisSize:MainAxisSize.min,children:[
                    Container(width:14,height:14,color:item.color),const SizedBox(width:4),Text(item.label),
                  ])]),
              if(data.layers[_layer].key=='forest') Text(data.forestSourceLabel),
            ],
            if(data.history.isNotEmpty)...[
              const Divider(),
              Text('Останні 30 днів',style:Theme.of(context).textTheme.titleLarge),
              const Text('Мінімальна і максимальна температура, опади. Минулі модельні дані.'),
              const SizedBox(height:12),
              Text('Температура · від ${data.history.map((d)=>d.tempMin).reduce(math.min).round()} до ${data.history.map((d)=>d.tempMax).reduce(math.max).round()} °C'),
              Semantics(label:'Графік температури. Точні значення нижче.',
                child:SizedBox(height:100,child:CustomPaint(painter:_HistoryPainter(data.history,false)))),
              Text('Опади · до ${data.history.map((d)=>d.rain).reduce(math.max).round()} мм за добу'),
              Semantics(label:'Графік опадів. Точні значення нижче.',
                child:SizedBox(height:80,child:CustomPaint(painter:_HistoryPainter(data.history,true)))),
              ExpansionTile(title:const Text('Дані за днями'),children:[
                for(final d in data.history) ListTile(title:Text(d.date),
                  subtitle:Text('${d.tempMin}…${d.tempMax} °C · ${d.rain} мм')),
              ]),
            ],
            const Text('Це орієнтовні дані, а не гарантія грибів чи безпечності місцевості.'),
          ],
        ),
    );
  }
}

class _WeatherGridView extends StatelessWidget {
  const _WeatherGridView({required this.size,required this.layer,required this.selected,required this.onSelect});
  final int size,selected;
  final AnalysisWeatherLayer layer;
  final ValueChanged<int> onSelect;
  @override
  Widget build(BuildContext context) {
    if(size!=3&&size!=5) return const Text('Карта недоступна.');
    final cells={for(final c in layer.cells)c.index:c};
    return AspectRatio(aspectRatio:1,child:Column(children:[
      for(var y=0;y<size;y++) Expanded(child:Row(children:[
        for(var x=0;x<size;x++) Expanded(child:Builder(builder:(_){
          final i=y*size+x,c=cells[i];
          if(c==null)return const SizedBox.shrink();
          final ink=c.color.computeLuminance()>0.45?Colors.black:Colors.white;
          return Semantics(label:'Клітинка ${i+1}: ${c.label}',selected:i==selected,button:true,
            child:Padding(padding:const EdgeInsets.all(1),child:TextButton(
              style:TextButton.styleFrom(backgroundColor:c.color,foregroundColor:ink,padding:EdgeInsets.zero,
                shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(3),side:BorderSide(
                  color:i==selected?ink:Colors.transparent,width:2))),
              onPressed:()=>onSelect(i),child:Text('${i+1}',maxLines:1,overflow:TextOverflow.ellipsis),
            )));
        })),
      ])),
    ]));
  }
}

class _HistoryPainter extends CustomPainter {
  const _HistoryPainter(this.days,this.rain);
  final List<WeatherHistoryDay> days;
  final bool rain;
  @override
  void paint(Canvas canvas,Size size) {
    if(days.isEmpty)return;
    final w=size.width/days.length;
    if(rain) {
      final max=math.max(1.0,days.map((d)=>d.rain).reduce(math.max));
      final p=Paint()..color=const Color(0xff0284c7);
      for(var i=0;i<days.length;i++){
        final h=days[i].rain/max*size.height;
        canvas.drawRect(Rect.fromLTWH(i*w,size.height-h,math.max(1,w-1),h),p);
      }
    } else {
      final lo=days.map((d)=>d.tempMin).reduce(math.min),hi=days.map((d)=>d.tempMax).reduce(math.max);
      final span=math.max(1.0,hi-lo);
      for(final high in [false,true]){
        final path=Path();
        for(var i=0;i<days.length;i++){
          final y=size.height-( (high?days[i].tempMax:days[i].tempMin)-lo)/span*size.height;
          if(i==0){path.moveTo((i+.5)*w,y);}else{path.lineTo((i+.5)*w,y);}
        }
        canvas.drawPath(path,Paint()..color=(high?const Color(0xffb45309):const Color(0xff0369a1))..strokeWidth=2..style=PaintingStyle.stroke);
      }
    }
  }
  @override
  bool shouldRepaint(covariant _HistoryPainter oldDelegate)=>oldDelegate.days!=days||oldDelegate.rain!=rain;
}
