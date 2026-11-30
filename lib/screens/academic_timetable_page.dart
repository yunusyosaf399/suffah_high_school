import 'package:flutter/material.dart';
import '../data/syllabus_repository.dart';
import '../data/staff_repository.dart';
import '../data/academic_timetable_repository.dart';
import '../data/school_errors.dart';

const _days=['Monday','Tuesday','Wednesday','Thursday','Friday','Saturday','Sunday'];
class AcademicTimetablePage extends StatefulWidget{
  const AcademicTimetablePage({super.key,required this.yearId,required this.year,required this.role,this.staffId='',this.classId=''});
  final String yearId,role,staffId,classId;final SyllabusData year;
  @override State<AcademicTimetablePage> createState()=>_AcademicTimetablePageState();
}
class _AcademicTimetablePageState extends State<AcademicTimetablePage>{
  final repo=SyllabusRepository();
  late final timetable=AcademicTimetableRepository(repo);
  bool get admin=>widget.role=='owner'||widget.role=='principal';
  bool get editable=>admin&&widget.year['status']!='archived';
  bool busy=false;String? error;
  List<SyllabusRecord> rows=[];
  List<TeacherAssignment> assignments=[];
  @override void initState(){super.initState();_run(_load);}
  Future<void> _load()async{
    rows=await timetable.load(widget.yearId,staffId:widget.role=='teacher'?widget.staffId:null,classId:widget.role=='parent'?widget.classId:null);
    if(editable)assignments=(await repo.list(repo.db.collection('teacher_assignments'))).map(TeacherAssignment.fromSnapshot).where((a)=>a.active&&a.subjectId.isNotEmpty).toList();
  }
  Future<void> _run(Future<void> Function() f)async{
    if(busy)return;setState((){busy=true;error=null;});
    try{await f();}catch(e){if(mounted)setState(()=>error=schoolErrorMessage(e));}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> _edit([SyllabusRecord? record])async{
    final old=record?.data();
    String? id=old?['assignmentId'] as String?;
    if(!assignments.any((a)=>a.id==id))id=null;
    int day=old?['weekday'] as int? ?? 1;
    int start=old?['startMinute'] as int? ?? 480,end=old?['endMinute'] as int? ?? 520;
    final value=await showDialog<SyllabusData>(context:context,builder:(ctx)=>StatefulBuilder(builder:(context,update)=>AlertDialog(
      scrollable:true,title:const Text('Teaching period'),content:SizedBox(width:480,child:Column(mainAxisSize:MainAxisSize.min,children:[
        DropdownButtonFormField<String>(initialValue:id,isExpanded:true,decoration:const InputDecoration(labelText:'Class / subject / teacher assignment'),
          items:[for(final a in assignments)DropdownMenuItem(value:a.id,child:Text(a.className+' · '+a.subject+' · '+a.staffId,overflow:TextOverflow.ellipsis))],onChanged:(v)=>update(()=>id=v)),
        DropdownButtonFormField<int>(initialValue:day,items:[for(var i=1;i<=7;i++)DropdownMenuItem(value:i,child:Text(_days[i-1]))],onChanged:(v)=>update(()=>day=v??1)),
        ListTile(title:Text('Start: '+timetableClock(start)),onTap:()async{final t=await showTimePicker(context:context,initialTime:TimeOfDay(hour:start~/60,minute:start%60));if(t!=null)update(()=>start=t.hour*60+t.minute);}),
        ListTile(title:Text('End: '+timetableClock(end)),onTap:()async{final t=await showTimePicker(context:context,initialTime:TimeOfDay(hour:(end~/60)%24,minute:end%60));if(t!=null)update(()=>end=t.hour*60+t.minute);}),
        if(end<=start)const Text('End time must be after start time.'),
      ])),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cancel')),FilledButton(onPressed:id==null||end<=start?null:(){
        final a=assignments.firstWhere((a)=>a.id==id);
        Navigator.pop(ctx,<String,dynamic>{'assignmentId':a.id,'staffId':a.staffId,'classId':a.classId,'className':a.className,'subjectId':a.subjectId,'subject':a.subject,'weekday':day,'startMinute':start,'endMinute':end});
      },child:const Text('Save'))])));
    if(value!=null&&mounted)await _run(()async{await timetable.save(widget.yearId,value,original:record);await _load();});
  }
  Future<void> _delete(SyllabusRecord doc)async{
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Remove period?'),content:const Text('Only the weekly timetable changes. Lesson records and examination marks remain unchanged.'),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Remove'))]));
    if(ok==true&&mounted)await _run(()async{await timetable.remove(widget.yearId,doc);await _load();});
  }
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Weekly timetable'),actions:[IconButton(onPressed:busy?null:()=>_run(_load),icon:const Icon(Icons.refresh))]),body:ListView(padding:const EdgeInsets.all(16),children:[
    Text(syllabusText(widget.year['title'])),const Text('Recurring weekly teaching periods · Pakistan school time'),
    if(editable)FilledButton.icon(onPressed:busy?null:()=>_edit(),icon:const Icon(Icons.add),label:const Text('Add teaching period')),
    if(busy)const LinearProgressIndicator(),if(error!=null)Text(error!),
    if(rows.isEmpty&&!busy)const Text('No timetable periods configured.'),
    for(var day=1;day<=7;day++)if(rows.any((d)=>d.data()?['weekday']==day))Card(child:ExpansionTile(initiallyExpanded:true,title:Text(_days[day-1]),children:[
      for(final doc in rows.where((d)=>d.data()?['weekday']==day))ListTile(title:Text(syllabusText(doc.data()?['subject'])+' · '+syllabusText(doc.data()?['className'])),subtitle:Text(timetableClock(doc.data()!['startMinute'] as int)+' – '+timetableClock(doc.data()!['endMinute'] as int)),
        onTap:editable&&!busy?()=>_edit(doc):null,trailing:editable?IconButton(onPressed:busy?null:()=>_delete(doc),icon:const Icon(Icons.delete_outline)):null),
    ])),
  ]));
}
