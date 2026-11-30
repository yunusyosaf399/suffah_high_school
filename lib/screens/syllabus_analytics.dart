import 'package:flutter/material.dart';
import '../data/syllabus_repository.dart';
import '../data/school_errors.dart';

/// Explicit refresh, cached future per mount. The dashboard does not create a
/// listener for every subject, and an analytics failure cannot block finance.
class SyllabusAnalyticsCard extends StatefulWidget{
  const SyllabusAnalyticsCard({super.key,this.yearId,this.onOpen});
  final String? yearId;
  final VoidCallback? onOpen;
  @override State<SyllabusAnalyticsCard> createState()=>_SyllabusAnalyticsCardState();
}
class _SyllabusAnalyticsCardState extends State<SyllabusAnalyticsCard>{
  late final repo=SyllabusRepository();
  late Future<(String,List<SyllabusData>)> _future=_load();
  Future<(String,List<SyllabusData>)> _load()async{
    final years=await repo.list(repo.years);
    final active=years.where((y)=>widget.yearId!=null?y.id==widget.yearId:y.data()['status']=='active').toList();
    if(active.isEmpty)return ('',<SyllabusData>[]);
    if(active.length>1)throw StateError('More than one academic year is active. Choose a year in Syllabus & Planning.');
    final year=active.single;
    return (syllabusText(year.data()['title']),await repo.analytics(year.id));
  }
  double _sum(Iterable<SyllabusData> rows,String key)=>rows.fold<double>(0,(n,d)=>n+(d[key] as num? ?? 0));
  double _ratio(num a,num b)=>b==0?0:(a/b).clamp(0.0,1.0).toDouble();
  String _percent(double v)=>(v*100).round().toString()+'%';
  @override Widget build(BuildContext context)=>Card(child:Padding(padding:const EdgeInsets.all(16),child:FutureBuilder(
    future:_future,builder:(context,snapshot){
      final data=snapshot.data;
      return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Row(children:[
          const Expanded(child:Text('Academic progress',style:TextStyle(fontSize:17,fontWeight:FontWeight.w800))),
          IconButton(tooltip:'Refresh academic analytics',onPressed:snapshot.connectionState==ConnectionState.waiting?null:()=>setState(()=>_future=_load()),icon:const Icon(Icons.refresh)),
        ]),
        if(snapshot.connectionState==ConnectionState.waiting)const LinearProgressIndicator()
        else if(snapshot.hasError)Text(schoolErrorMessage(snapshot.error!))
        else if(data==null||data.$1.isEmpty)const Text('No active academic year. Open Syllabus & Planning to create or activate a year.')
        else...[
          Text(data.$1),
          const SizedBox(height:12),
          Wrap(spacing:14,runSpacing:10,children:[
            _metric('Completed',_percent(_ratio(_sum(data.$2,'completed'),_sum(data.$2,'total')))),
            _metric('Planned by today',_percent(_ratio(_sum(data.$2,'planned'),_sum(data.$2,'total')))),
            _metric('Periods overdue',_sum(data.$2,'overdue').toStringAsFixed(1)),
            _metric('Published subjects',data.$2.where((d)=>d['published']==true).length.toString()),
            _metric('Draft subjects',data.$2.where((d)=>d['published']!=true).length.toString()),
          ]),
          const SizedBox(height:12),
          LinearProgressIndicator(value:_ratio(_sum(data.$2,'completed'),_sum(data.$2,'total'))),
          const SizedBox(height:16),
          const Text('Class-wise completion',style:TextStyle(fontWeight:FontWeight.bold)),
          if(data.$2.isEmpty)const Text('No curriculum plans yet.'),
          for(final name in data.$2.map((d)=>syllabusText(d['class'])).toSet().toList()..sort())
            _classRow(name,data.$2.where((d)=>d['class']==name)),
          const SizedBox(height:8),
          const Text('Progress is weighted by scheduled teaching periods. Unscheduled topics count toward the total but not the planned-to-date target.',style:TextStyle(fontSize:11)),
        ],
        if(widget.onOpen!=null)TextButton(onPressed:widget.onOpen,child:const Text('Open syllabus & planning')),
      ]);
    })));
  Widget _metric(String label,String value)=>ConstrainedBox(constraints:const BoxConstraints(minWidth:110),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    Text(value,style:const TextStyle(fontSize:20,fontWeight:FontWeight.bold)),Text(label,style:const TextStyle(fontSize:12)),
  ]));
  Widget _classRow(String name,Iterable<SyllabusData> rows){
    final total=_sum(rows,'total'),done=_sum(rows,'completed');
    final progress=_ratio(done,total);
    return Padding(padding:const EdgeInsets.only(top:9),child:Column(children:[
      Row(children:[Expanded(child:Text(name)),Text(total==0?'Not published':_percent(progress))]),
      const SizedBox(height:4),LinearProgressIndicator(value:progress),
    ]));
  }
}
