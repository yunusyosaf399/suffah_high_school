import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../data/analytics_period.dart';
import '../data/finance_models.dart';
import '../data/school_report_batch.dart';

/// Missing or unverifiable data is a gap, never an invented zero.
double? intelligenceRate(num numerator, num denominator) =>
    denominator > 0 && numerator.isFinite && denominator.isFinite &&
        numerator >= 0 && numerator <= denominator
    ? numerator * 100 / denominator : null;

double? intelligenceAttendance(Map<String,int> counts) {
  final attended=(counts['present']??0)+(counts['late']??0);
  return intelligenceRate(attended, attended+(counts['absent']??0)+(counts['leave']??0));
}

class IntelligenceMonth {
  const IntelligenceMonth(this.label, this.attendance, this.fees, this.academic);
  final String label;
  final double? attendance, fees, academic;
  List<double?> get values => [attendance, fees, academic];
}

class IntelligenceSnapshot {
  const IntelligenceSnapshot({required this.months, this.students, this.today,
    this.collection, this.outstanding, this.submitted, this.currentMonth,
    this.historyIncomplete=false, this.academicUnavailable=false});
  final List<IntelligenceMonth> months;
  final int? students, outstanding, submitted;
  final double? today, collection;
  final String? currentMonth;
  final bool historyIncomplete, academicUnavailable;
}

class SchoolIntelligenceDashboard extends StatefulWidget {
  const SchoolIntelligenceDashboard({super.key, required this.revision,
    required this.batch, required this.onStudents, required this.onAttendance,
    required this.onFinance, required this.onExams, this.loader});
  final int revision;
  final SchoolReportBatch batch;
  final VoidCallback onStudents,onAttendance,onFinance,onExams;
  final Future<IntelligenceSnapshot> Function()? loader;
  @override
  State<SchoolIntelligenceDashboard> createState()=>_SchoolIntelligenceDashboardState();
}

class _SchoolIntelligenceDashboardState extends State<SchoolIntelligenceDashboard> {
  late Future<IntelligenceSnapshot> _future;
  int _selected=5;
  @override
  void initState(){super.initState();_future=_load();}
  @override
  void didUpdateWidget(covariant SchoolIntelligenceDashboard oldWidget){
    super.didUpdateWidget(oldWidget);
    if(oldWidget.revision!=widget.revision || oldWidget.batch!=widget.batch){
      _selected=5;_future=_load();
    }
  }

  Future<T?> _optional<T>(Future<T> Function() read) async {
    try{return await read().timeout(const Duration(seconds:60));}
    catch(_){return null;}
  }

  Future<IntelligenceSnapshot> _load() async {
    if(widget.loader!=null)return widget.loader!();
    final db=FirebaseFirestore.instance;
    final uid=FirebaseAuth.instance.currentUser?.uid;
    if(uid==null)throw StateError('Sign in to load analytics.');
    void check(){
      if(FirebaseAuth.instance.currentUser?.uid!=uid)throw StateError('Session changed.');
    }
    final now=DateTime.now().toUtc().add(const Duration(hours:5));
    final period=AnalyticsPeriod(AnalyticsScope.month,now.year,now.month);
    final periods=[for(var i=5;i>=0;i--)
      AnalyticsPeriod(AnalyticsScope.month,DateTime(now.year,now.month-i).year,
        DateTime(now.year,now.month-i).month)];
    final day=period.monthKey+'-'+now.day.toString().padLeft(2,'0');
    // Reuse the same in-flight live reports as the finance and attendance panels.
    final finance=_optional(()=>widget.batch.finance(period));
    final attendance=_optional(()=>widget.batch.attendance(period));
    final students=_optional(() async =>
        (await db.collection('students').where('active',isEqualTo:true).count().get()).count);
    final submitted=_optional(() async =>
        (await db.collection('examinations').where('resultStatus',isEqualTo:'submitted').count().get()).count);
    // Closed months use compact verified reports only. Do not silently trigger
    // five more full attendance scans when published reports are absent.
    final historical=Future.wait(periods.take(5).map((p)=>_optional(()async{
      final doc=await db.collection('school_analytics_months').doc(p.monthKey)
          .get(const GetOptions(source:Source.server));
      check();
      final data=doc.data();
      return data==null?null:PublishedAnalyticsMonth.parse(p.monthKey,data,DateTime.now());
    })));
    // Issued DMCs are immutable official results, grouped by issue month.
    // A strict limit avoids truncating a large dataset into a misleading mean.
    final academic=_optional(()async{
      final rows=await analyticsDocuments(db.collection('dmc_cards')
        .where('issueDate',isGreaterThanOrEqualTo:periods.first.fromDay)
        .where('issueDate',isLessThanOrEqualTo:day).orderBy('issueDate'),
        limit:3000,checkAccount:check);
      final sums=<String,double>{},counts=<String,int>{};
      for(final row in rows){
        final data=row.data(),date=data['issueDate'],score=data['percentage'];
        if(date is! String||date.length!=10||score is! num||
          !score.isFinite||score<0||score>100)continue;
        final month=date.substring(0,7);
        sums.update(month,(v)=>v+score.toDouble(),ifAbsent:()=>score.toDouble());
        counts.update(month,(v)=>v+1,ifAbsent:()=>1);
      }
      return {for(final e in sums.entries)e.key:e.value/counts[e.key]!};
    });
    final f=await finance,a=await attendance,h=await historical,results=await academic;
    final studentCount=await students,reviewCount=await submitted;
    check();
    final totals=f?.feesByMonth[period.monthKey];
    return IntelligenceSnapshot(
      students:studentCount,today:a?.trend[day],
      collection:totals==null?null:intelligenceRate(totals.paid,totals.billed),
      outstanding:f==null?null:totals?.outstanding??0,submitted:reviewCount,
      currentMonth:period.label,historyIncomplete:h.any((v)=>v==null),
      academicUnavailable:results==null,
      months:[
        for(var i=0;i<periods.length;i++) IntelligenceMonth(
          AnalyticsPeriod.names[periods[i].month-1].substring(0,3),
          i==5?(a==null?null:intelligenceAttendance(a.counts)):
            h[i]==null?null:intelligenceAttendance(h[i]!.counts),
          i==5?(totals==null?null:intelligenceRate(totals.paid,totals.billed)):
            h[i]==null?null:intelligenceRate(h[i]!.fees.paid,h[i]!.fees.billed),
          results?[periods[i].monthKey]),
      ],
    );
  }

  String _percent(double? v)=>v==null?'—':'${v.toStringAsFixed(1)}%';
  @override
  Widget build(BuildContext context){
    final colors=Theme.of(context).colorScheme;
    final dark=colors.brightness==Brightness.dark;
    final green=dark?const Color(0xFF72DDA5):const Color(0xFF087B48);
    final amber=dark?const Color(0xFFFFC078):const Color(0xFFA6500D);
    return Card(margin:EdgeInsets.zero, elevation:0,child:Padding(
      padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Row(children:[
          Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text('School Intelligence',style:Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight:FontWeight.w800)),
            Text('Live overview · Pakistan school time',style:TextStyle(color:colors.onSurfaceVariant,fontSize:11)),
          ])),
          IconButton(tooltip:'Refresh school intelligence',icon:const Icon(Icons.refresh),onPressed:(){
            setState(()=>_future=_load());
          }),
        ]),
        const SizedBox(height:12),
        FutureBuilder<IntelligenceSnapshot>(future:_future,builder:(context,snapshot){
          if(snapshot.connectionState==ConnectionState.waiting){
            return const Padding(padding:EdgeInsets.symmetric(vertical:22),child:Column(children:[
              LinearProgressIndicator(),SizedBox(height:12),Text('Loading verified school indicators…')]));
          }
          if(snapshot.hasError||!snapshot.hasData){
            return const Text('School intelligence could not be verified. Refresh to retry.');
          }
          final data=snapshot.data!;
          final flags=[data.today==null?null:data.today!<75,
            data.outstanding==null?null:data.outstanding!>0,
            data.submitted==null?null:data.submitted!>0];
          final known=flags.whereType<bool>().length;
          final attention=flags.where((v)=>v==true).length;
          final metrics=[
            _Indicator('Active students',data.students?.toString()??'—',Icons.groups_outlined,colors.primary,widget.onStudents),
            _Indicator('Attendance today',_percent(data.today),Icons.fact_check_outlined,green,widget.onAttendance),
            _Indicator('Fee collection',_percent(data.collection),Icons.payments_outlined,colors.primary,widget.onFinance),
            _Indicator('Requires attention',known==0?'—':known<flags.length?'$attention+':'$attention',Icons.flag_outlined,amber,null),
          ];
          final selected=data.months.isEmpty?null:data.months[_selected.clamp(0,data.months.length-1).toInt()];
          return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            LayoutBuilder(builder:(context,c){
              final columns=c.maxWidth>=760?4:2;
              final width=(c.maxWidth-(columns-1)*8)/columns;
              return Wrap(spacing:8,runSpacing:8,children:[
                for(final metric in metrics) SizedBox(width:width,child:_MetricTile(metric:metric)),
              ]);
            }),
            const SizedBox(height:18),
            Text('School performance trend',style:Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight:FontWeight.w800)),
            Text('Six months ending ${data.currentMonth??'this month'}',style:TextStyle(fontSize:11,color:colors.onSurfaceVariant)),
            const SizedBox(height:12),
            if(selected!=null) ...[
              Text(selected.label,style:TextStyle(fontWeight:FontWeight.w700,color:colors.onSurfaceVariant)),
              const SizedBox(height:6),
              Wrap(spacing:16,runSpacing:8,children:[
                for(final (label,value,color) in [
                  ('Attendance',selected.attendance,colors.primary),
                  ('Fee collection',selected.fees,green),
                  ('Issued DMC average',selected.academic,amber),
                ]) Row(mainAxisSize:MainAxisSize.min,children:[
                  Container(width:4,height:31,decoration:BoxDecoration(color:color,borderRadius:BorderRadius.circular(4))),
                  const SizedBox(width:6),
                  Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                    Text(label,style:const TextStyle(fontSize:11)),
                    Text(_percent(value),style:const TextStyle(fontWeight:FontWeight.w800,fontSize:16)),
                  ]),
                ]),
              ]),
              const SizedBox(height:10),
              Semantics(label:'Six-month performance chart. Select a month using the controls below.',
                child:LayoutBuilder(builder:(context,c)=>GestureDetector(
                  behavior:HitTestBehavior.opaque,
                  onTapDown:(details){
                    final index=((details.localPosition.dx-36)/(c.maxWidth-48)*(data.months.length-1)).round().clamp(0,data.months.length-1).toInt();
                    setState(()=>_selected=index);
                  },
                  child:SizedBox(height:210,width:double.infinity,child:CustomPaint(
                    painter:_IntelligencePainter(data.months,_selected,colors,green,amber),
                  )),
                ))),
              Wrap(spacing:4,runSpacing:4,children:[
                for(var i=0;i<data.months.length;i++) ChoiceChip(
                  label:Text(data.months[i].label),selected:_selected.clamp(0,data.months.length-1)==i,
                  visualDensity:VisualDensity.compact,
                  onSelected:(_)=>setState(()=>_selected=i)),
              ]),
            ],
            if(data.historyIncomplete) const Padding(padding:EdgeInsets.only(top:6),
              child:Text('Historical gaps: verified monthly summaries are not available for every month.',style:TextStyle(fontSize:11))),
            if(data.academicUnavailable) const Text('Issued DMC history unavailable; refresh or review the detailed examination reports.',style:TextStyle(fontSize:11)),
            const SizedBox(height:6),
            Text('Attendance uses recorded marks only (present + late). Fees use paid amounts against bills issued in each month. Academic values are averages of issued DMC percentages by issue month, not all examination marks.',
              style:TextStyle(fontSize:11,color:colors.onSurfaceVariant)),
            const Divider(height:26),
            Text('Action required',style:Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight:FontWeight.w800)),
            Text('Flagged categories · current attendance, current-month fees and all submitted papers',style:TextStyle(fontSize:11,color:colors.onSurfaceVariant)),
            _action('Attendance below 75% today',data.today==null?'Not recorded':data.today!<75?_percent(data.today):'No alert',widget.onAttendance),
            _action('Outstanding current-month fees',data.outstanding==null?'Unavailable':financeMoney(data.outstanding!),widget.onFinance),
            _action('Exam papers awaiting review',data.submitted?.toString()??'Unavailable',widget.onExams),
            if(known<flags.length)Text('Some indicators are unavailable. The alert count may be incomplete.',style:TextStyle(color:colors.onSurfaceVariant,fontSize:11)),
          ]);
        }),
      ]),
    ));
  }
  Widget _action(String title,String value,VoidCallback open)=>ListTile(
    dense:true,contentPadding:EdgeInsets.zero,title:Text(title),
    subtitle:Text(value,style:const TextStyle(fontWeight:FontWeight.w700)),
    trailing:const Icon(Icons.chevron_right),onTap:open);
}

class _Indicator {
  const _Indicator(this.label,this.value,this.icon,this.color,this.open);
  final String label,value;
  final IconData icon;
  final Color color;
  final VoidCallback? open;
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({required this.metric});
  final _Indicator metric;
  @override
  Widget build(BuildContext context){
    final colors=Theme.of(context).colorScheme;
    return Material(
      color:colors.surfaceContainerLow,
      shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(13),
        side:BorderSide(color:colors.outlineVariant)),
      child:InkWell(borderRadius:BorderRadius.circular(13),onTap:metric.open,
        child:Padding(padding:const EdgeInsets.all(11),child:Column(
          crossAxisAlignment:CrossAxisAlignment.start,children:[
            Row(children:[Icon(metric.icon,color:metric.color,size:18),const Spacer(),
              if(metric.open!=null)Icon(Icons.arrow_outward,size:13,color:colors.onSurfaceVariant)]),
            const SizedBox(height:9),
            Text(metric.label,style:TextStyle(color:colors.onSurfaceVariant,fontSize:12)),
            const SizedBox(height:4),
            FittedBox(fit:BoxFit.scaleDown,alignment:Alignment.centerLeft,
              child:Text(metric.value,style:TextStyle(color:metric.color,fontSize:27,fontWeight:FontWeight.w800))),
          ],
        ))),
    );
  }
}

class _IntelligencePainter extends CustomPainter {
  _IntelligencePainter(this.months,this.selected,this.colors,this.green,this.amber);
  final List<IntelligenceMonth> months;
  final int selected;
  final ColorScheme colors;
  final Color green,amber;
  @override
  void paint(Canvas canvas,Size size){
    if(size.width<60||size.height<40||months.isEmpty)return;
    const left=36.0,top=12.0;
    final right=size.width-12,bottom=size.height-20;
    double x(int i)=>months.length==1?(left+right)/2:left+(right-left)*i/(months.length-1);
    double y(double value)=>bottom-(bottom-top)*value/100;
    void label(String text,Offset offset){
      final painter=TextPainter(text:TextSpan(text:text,style:TextStyle(fontSize:10,color:colors.onSurfaceVariant)),textDirection:TextDirection.ltr)..layout();
      painter.paint(canvas,offset);
    }
    for(var i=0;i<=4;i++){
      final value=i*25.0,yy=y(value);
      canvas.drawLine(Offset(left,yy),Offset(right,yy),Paint()..color=colors.outlineVariant);
      label('${value.round()}%',Offset(0,yy-6));
    }
    final index=selected.clamp(0,months.length-1).toInt();
    canvas.drawLine(Offset(x(index),top),Offset(x(index),bottom),Paint()..color=colors.onSurfaceVariant..strokeWidth=1);
    final seriesColors=[colors.primary,green,amber];
    for(var s=0;s<3;s++){
      final pen=Paint()..color=seriesColors[s]..strokeWidth=2.6..strokeCap=StrokeCap.round;
      Offset? previous;
      for(var i=0;i<months.length;i++){
        final v=months[i].values[s];
        if(v==null||!v.isFinite||v<0||v>100){previous=null;continue;}
        final point=Offset(x(i),y(v));
        if(previous!=null)canvas.drawLine(previous,point,pen);
        canvas.drawCircle(point,i==index?5:3,pen);
        previous=point;
      }
    }
    for(var i=0;i<months.length;i++)label(months[i].label,Offset(x(i)-10,bottom+5));
  }
  @override
  bool shouldRepaint(covariant _IntelligencePainter oldDelegate)=>
    oldDelegate.months!=months||oldDelegate.selected!=selected||oldDelegate.colors!=colors||
    oldDelegate.green!=green||oldDelegate.amber!=amber;
}
