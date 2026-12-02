import '../data/analytics_period.dart';
import 'dart:math' as math;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../data/finance_models.dart';
import '../data/inventory_catalog.dart';
import '../data/school_errors.dart';
import 'owner_analytics.dart';

const _muted = Color(0xFF68647D);
const _pale = Color(0xFFF1EBFC);
const _palette = [dashboardPurple, Color(0xFF9870E1), Color(0xFFC4ABF5),
  Color(0xFFE0D3FA), Color(0xFF8065A8), Color(0xFFA99AC8)];

class OwnerOverview extends StatefulWidget {
  const OwnerOverview({super.key, required this.slideshow,
    required this.examCard,this.refreshRevision=0,this.period});
  final AnalyticsPeriod? period;
  final int refreshRevision;
  final bool slideshow;
  final Widget examCard;

  @override
  State<OwnerOverview> createState() => _OwnerOverviewState();
}

class _OwnerOverviewState extends State<OwnerOverview> {
  final _db = FirebaseFirestore.instance;
  AnalyticsPeriod get _period=>widget.period??AnalyticsPeriod.current();
  late var _fees = _loadFees();
  late var _sales = _loadSales();
  late var _attendance = _loadAttendance();

  @override
  void initState() {
    super.initState();
    _observeLoads();
  }
  void _observeLoads(){
    for (final f in [_fees, _sales, _attendance]) {
      f.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    }
  }

  @override
  void didUpdateWidget(covariant OwnerOverview oldWidget){
    super.didUpdateWidget(oldWidget);
    if(oldWidget.refreshRevision!=widget.refreshRevision||oldWidget.period!=widget.period){
      _fees=_loadFees();_sales=_loadSales();_attendance=_loadAttendance();_observeLoads();
    }
  }
  Future<List<FinanceBill>> _loadFees()async=>
    (await analyticsDocuments(_period.constrain(_db.collection('finance_fee_bills'),'month'))).map(FinanceBill.fromSnapshot).toList();
  Future<Map<String,Map<String,int>>> _loadSales()async{
    final period=_period;
    final results=await Future.wait([
      analyticsDocuments(_db.collection('inventory_items')),
      analyticsDocuments(period.constrainTimestamp(_db.collection('inventory_sales'),'soldAt')),
    ]);
    final catalog={for(final d in results[0])d.id:d.data()},groups=<String,Map<String,int>>{};
    for(final d in results[1]){
      final data=d.data(),dept=data['department'];
      if(dept is! String)continue;
      final category=inventoryCategoryLabel(dept,(data['category']??catalog[data['itemId']]?['category']??'other').toString());
      final amount=(data['totalMinor'] as num?)?.toInt()??0;
      if(amount<=0)continue;
      groups.putIfAbsent(dept,()=>{}).update(category,(v)=>v+amount,ifAbsent:()=>amount);
    }
    return groups;
  }
  Future<Map<String,double?>> _loadAttendance()async{
    final period=_period;
    final days=await analyticsDocuments(period.constrain(_db.collection('attendance_days'),'date',days:true));
    final counts=<String,List<int>>{};
    for(var i=0;i<days.length;i+=8){
      await Future.wait(days.skip(i).take(8).map((day)async{
        final key=(day.data()['date']??'').toString();
        if(key.length!=10)return;
        final bucket=period.scope==AnalyticsScope.all?key.substring(0,4):period.scope==AnalyticsScope.year?key.substring(0,7):key;
        final marks=await day.reference.collection('marks').get(const GetOptions(source:Source.server));
        final count=counts.putIfAbsent(bucket,()=>[0,0]);
        for(final mark in marks.docs){final status=mark.data()['status'];if(['present','late','absent','leave'].contains(status)){count[1]++;if(status=='present'||status=='late')count[0]++;}}
      }));
    }
    return {for(final e in counts.entries)e.key:e.value[1]==0?null:e.value[0]*100/e.value[1]};
  }

  Widget _loaded<T>(Future<T> future, Widget Function(T) builder, {String title = 'Analytics'}) =>
    FutureBuilder<T>(future: future, builder: (context, snapshot) {
      if (snapshot.hasError) return Card(child: ListTile(title: Text(title),
        subtitle: Text(schoolErrorMessage(snapshot.error!))));
      if (snapshot.connectionState==ConnectionState.waiting||!snapshot.hasData) return const DashboardSkeleton();
      return builder(snapshot.data as T);
    });

  Widget _panel(String title, String subtitle, IconData icon, Widget body, {Widget? filter}) =>
    Card(margin: EdgeInsets.zero, child: Padding(padding: const EdgeInsets.all(10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Container(padding: const EdgeInsets.all(8), decoration: BoxDecoration(color:_pale,
            borderRadius: BorderRadius.circular(10)), child: Icon(icon,color:dashboardPurple,size:23)),
          const SizedBox(width:9),
          Expanded(child: Text(title, maxLines:2,overflow:TextOverflow.ellipsis,style: const TextStyle(fontSize:15,fontWeight:FontWeight.w800))),
        ]),
        const SizedBox(height:5),
        Text(subtitle,maxLines:2,overflow:TextOverflow.ellipsis,style:TextStyle(fontSize:11,color:Theme.of(context).colorScheme.onSurfaceVariant)),
        if(filter != null) Align(alignment:Alignment.centerRight,child:filter),
        const SizedBox(height:8),
        body,
      ])));

  Widget _feeChart() => _loaded(_fees, (data) {
    final labels = data.map((b)=>_period.scope==AnalyticsScope.all&&b.month.length>=4?b.month.substring(0,4):b.month).where((m)=>m.isNotEmpty).toSet().toList()..sort();
    final paid = <double>[], due = <double>[];
    for(final label in labels) {
      final bills=data.where((b)=>_period.scope==AnalyticsScope.all?b.month.startsWith(label):b.month==label);
      paid.add(bills.fold<double>(0,(s,b)=>s+b.paidMinor/100));
      due.add(bills.fold<double>(0,(s,b)=>s+math.max(0,b.remainingMinor)/100));
    }
    return _panel('Fees analytics',_period.label+' · Paid vs outstanding by bill period',Icons.payments_outlined,
      Column(children:[
        _AnimatedPlot(painter:(t)=>_TrendPainter(labels.map((m)=>m.length==7?m.substring(5):m).toList(),
          paid,due,progress:t)),
        const SizedBox(height:8),
        const Wrap(spacing:12,runSpacing:4,children:[
          _Legend('Paid',dashboardPurple),_Legend('Outstanding',Color(0xFFC4ABF5)),
        ]),
      ]));
  }, title:'Fees analytics');

  Widget _salesChart(String dept) => _loaded(_sales, (data) {
    final groups=data[dept]??{};
    final sorted=groups.entries.toList()..sort((a,b)=>b.value.compareTo(a.value));
    final entries=sorted.take(3).toList();
    if(sorted.length>3) entries.add(MapEntry('Remaining categories',sorted.skip(3).fold<int>(0,(s,e)=>s+e.value)));
    final total=entries.fold<int>(0,(s,e)=>s+e.value);
    return _panel(dept=='canteen'?'Canteen sales':'Stationery analytics',
      _period.label+' · Sales by product category',dept=='canteen'?Icons.restaurant:Icons.edit_outlined,
      LayoutBuilder(builder:(context,c){
        final ring = SizedBox(height:106,child:Stack(alignment:Alignment.center,children:[
          _AnimatedPlot(height:106,painter:(t)=>_RingPainter(entries.map((e)=>e.value.toDouble()).toList(),t)),
          SizedBox(width:100,child:Column(mainAxisSize:MainAxisSize.min,children:[
            FittedBox(fit:BoxFit.scaleDown,child:Text(financeMoney(total),style:const TextStyle(fontWeight:FontWeight.w800,fontSize:16))),
            Text('Total sales',style:TextStyle(fontSize:11,color:Theme.of(context).colorScheme.onSurfaceVariant)),
          ])),
        ]));
        final legend = Column(mainAxisSize:MainAxisSize.min,children:[
          if(entries.isEmpty)Text('No sales in this period',style:TextStyle(color:Theme.of(context).colorScheme.onSurfaceVariant)),
          for(var i=0;i<entries.length;i++) Padding(padding:const EdgeInsets.only(top:5),
            child:Row(children:[Expanded(child:_Legend(entries[i].key,_palette[i])),
              Text('${(entries[i].value*100/total).toStringAsFixed(0)}%',style:const TextStyle(fontSize:11,fontWeight:FontWeight.w700))])),
        ]);
        return ConstrainedBox(constraints:const BoxConstraints(minHeight:106),child:c.maxWidth>=285
          ? Row(children:[SizedBox(width:c.maxWidth*.49,child:ring),const SizedBox(width:8),Expanded(child:legend)])
          : Column(children:[ring,legend]));
      }));
  },title:dept=='canteen'?'Canteen sales':'Stationery analytics');

  Widget _attendanceChart() => _loaded(_attendance,(data){
    final values=data.entries.toList()..sort((a,b)=>a.key.compareTo(b.key));
    final selected=values;
    return _panel('Attendance trend',_period.label+' · Present + late / recorded marks',Icons.event_available_outlined,
      Column(children:[
        _AnimatedPlot(painter:(t)=>_TrendPainter(selected.map((e)=>e.key.length>=7?e.key.substring(5):e.key).toList(),
          selected.map((e)=>e.value).toList(),const [],progress:t,line:true)),
        if(selected.every((e)=>e.value==null))const Text('No attendance recorded in this period.'),
        Text('Missing registers are gaps, not zero attendance.',style:TextStyle(fontSize:10,color:Theme.of(context).colorScheme.onSurfaceVariant)),
      ]));
  },title:'Attendance trend');

  @override
  Widget build(BuildContext context) => OwnerAnalytics(
    key:const ValueKey('school_detail_analytics'),slideshow:widget.slideshow,
    refreshRevision:widget.refreshRevision,period:_period,leadingGroups:[
      [_feeChart(),_salesChart('canteen'),_salesChart('stationery')],
      [_attendanceChart(),widget.examCard],
    ],
  );
}

class _Legend extends StatelessWidget {
  const _Legend(this.text,this.color);
  final String text;
  final Color color;
  @override
  Widget build(BuildContext context)=>Row(mainAxisSize:MainAxisSize.min,children:[
    Icon(Icons.circle,size:10,color:color),const SizedBox(width:5),
    Flexible(child:Text(text,style:const TextStyle(fontSize:11),maxLines:2,overflow:TextOverflow.ellipsis)),
  ]);
}

class _AnimatedPlot extends StatelessWidget {
  const _AnimatedPlot({required this.painter,this.height=130});
  final CustomPainter Function(double) painter;
  final double height;
  @override
  Widget build(BuildContext context)=>TweenAnimationBuilder<double>(
    tween:Tween(begin:0,end:1),duration:MediaQuery.disableAnimationsOf(context)?Duration.zero:const Duration(milliseconds:850),
    curve:Curves.easeOutCubic,builder:(context,t,_)=>SizedBox(height:height,width:double.infinity,
      child:CustomPaint(painter:painter(t))));
}

class _RingPainter extends CustomPainter {
  const _RingPainter(this.values,this.progress);
  final List<double> values;
  final double progress;
  @override
  void paint(Canvas canvas,Size size){
    final radius=math.max(0.0,math.min(size.width,size.height)/2-13);
    final rect=Rect.fromCircle(center:size.center(Offset.zero),radius:radius);
    final brush=Paint()..style=PaintingStyle.stroke..strokeWidth=21;
    canvas.drawArc(rect,0,2*math.pi,false,brush..color=_pale);
    final total=values.fold<double>(0,(s,v)=>s+v);
    if(total<=0)return;
    var angle=-math.pi/2;
    for(var i=0;i<values.length;i++){
      final sweep=2*math.pi*values[i]/total;
      canvas.drawArc(rect,angle,sweep*progress,false,brush..color=_palette[i%_palette.length]);
      angle+=sweep;
    }
  }
  @override bool shouldRepaint(covariant _RingPainter old)=>true;
}

class _TrendPainter extends CustomPainter {
  const _TrendPainter(this.labels,this.first,this.second,{required this.progress,this.line=false});
  final List<String> labels;
  final List<double?> first,second;
  final double progress;
  final bool line;
  void _text(Canvas c,String s,Offset o){
    final p=TextPainter(text:TextSpan(text:s,style:const TextStyle(fontSize:9,color:_muted)),
      textDirection:TextDirection.ltr)..layout();p.paint(c,o);
  }
  @override
  void paint(Canvas canvas,Size size){
    final left=42.0, top=8.0, bottom=size.height-22, width=math.max(1.0,size.width-left-8);
    final height=math.max(1.0,bottom-top);
    final max=line?100.0:[...first,...second].whereType<double>().fold<double>(1,(v,x)=>math.max(v,x));
    for(var i=0;i<=4;i++){
      final y=top+height*i/4;
      canvas.drawLine(Offset(left,y),Offset(size.width-4,y),Paint()..color=const Color(0xFFE8E4F0));
      final value=max*(1-i/4);
      _text(canvas,line?'${value.round()}%':value>=1000?'${(value/1000).toStringAsFixed(1)}k':value.round().toString(),Offset(0,y-5));
    }
    final step=width/math.max(1,labels.length);
    double x(int i)=>left+step*(i+.5);
    double y(double v)=>bottom-height*(v/max)*progress;
    final brush=Paint()..color=dashboardPurple..strokeWidth=2.4;
    if(line){
      Offset? previous;
      for(var i=0;i<first.length;i++){
        final value=first[i];
        if(value==null){previous=null;continue;}
        final point=Offset(x(i),y(value));
        if(previous!=null)canvas.drawLine(previous,point,brush);
        canvas.drawCircle(point,3,brush);
        previous=point;
      }
    }else{
      for(var i=0;i<first.length;i++){
        final a=first[i]??0,b=second[i]??0,bar=step*.28;
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTRB(x(i)-bar,y(a),x(i),bottom),const Radius.circular(2)),brush..color=dashboardPurple);
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTRB(x(i)+2,y(b),x(i)+bar+2,bottom),const Radius.circular(2)),brush..color=const Color(0xFFC4ABF5));
      }
    }
    for(var i=0;i<labels.length;i++){
      if(labels.length>7&&i%2!=0)continue;
      _text(canvas,labels[i],Offset(x(i)-10,bottom+5));
    }
  }
  @override bool shouldRepaint(covariant _TrendPainter old)=>true;
}
