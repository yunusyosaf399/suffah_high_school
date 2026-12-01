import 'package:flutter/material.dart';
import '../data/syllabus_repository.dart';
import '../data/staff_repository.dart';
import '../data/academic_timetable_repository.dart';
import '../data/school_errors.dart';
import '../data/timetable_generator.dart';
import 'timetable_generation_page.dart';
import '../data/academic_print_documents.dart';
import 'school_print_wizard.dart';

const _days=['Monday','Tuesday','Wednesday','Thursday','Friday','Saturday','Sunday'];
class AcademicTimetablePage extends StatefulWidget{
  const AcademicTimetablePage({super.key,required this.yearId,required this.year,required this.role,this.staffId='',this.classId='',this.teacherName=''});
  final String yearId,role,staffId,classId,teacherName;final SyllabusData year;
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
  Map<String,StaffMember> staff={};
  String _classFilter='',_teacherFilter='';
  String _teacherName(String id){final member=staff[id];return member==null||member.fullName.trim().isEmpty?id:member.fullName;}
  String _teacherLabel(String id){if(widget.role=='teacher'&&id==widget.staffId&&widget.teacherName.isNotEmpty)return widget.teacherName+' · '+id;final member=staff[id];return member==null||member.fullName.trim().isEmpty?id:member.fullName+' · '+member.staffNo;}
  @override void initState(){super.initState();_run(_load);}
  Future<void> _load()async{
    if(widget.role=='teacher'&&widget.staffId.isEmpty||widget.role=='parent'&&widget.classId.isEmpty)throw StateError('No verified teaching or child class assignment.');
    rows=[];
    rows=await timetable.load(widget.yearId,staffId:widget.role=='teacher'?widget.staffId:null,classId:widget.role=='parent'?widget.classId:null);
    if(admin){
      final docs=await repo.list(repo.db.collection('staff'));
      staff={for(final d in docs)d.id:StaffMember.fromSnapshot(d)};
      if(editable){
        assignments=(await repo.list(repo.db.collection('teacher_assignments'))).map(TeacherAssignment.fromSnapshot)
          .where((a)=>a.active&&a.subjectId.isNotEmpty&&staff[a.staffId]?.active==true&&staff[a.staffId]?.isTeacher==true).toList()
          ..sort((a,b){final c=a.className.compareTo(b.className);return c!=0?c:a.subject.compareTo(b.subject);});
      }
    }
    if(!rows.any((d)=>d.data()?['classId']==_classFilter))_classFilter='';
    if(!rows.any((d)=>d.data()?['staffId']==_teacherFilter))_teacherFilter='';
  }
  Future<void> _run(Future<void> Function() f)async{
    if(busy)return;setState((){busy=true;error=null;});
    try{await f();}catch(e){if(mounted)setState(()=>error=schoolErrorMessage(e));}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> _generate()async{
    await _run(()async{
      final revision=await timetable.revision(widget.yearId);
      await _load();
      final classes=(await repo.classes()).where((c)=>c.active).toList();
      final demands=<TimetableDemand>[];
      for(final c in classes){
        final subjects=(await repo.subjects(c.id)).where((s)=>s.active);
        for(final subject in subjects){
          demands.add(TimetableDemand(classId:c.id,className:c.label,subjectId:subject.id,subject:subject.name,
            weeklyPeriods:subject.weeklyPeriods,assignments:assignments.where((a)=>a.classId==c.id&&a.subjectId==subject.id).toList()));
        }
      }
      if(await timetable.revision(widget.yearId)!=revision)throw StateError('Timetable changed. Refresh and retry.');
      if(!mounted)return;
      if(demands.isEmpty)throw StateError('Create active class subjects and teacher assignments first.');
      await Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>TimetableGenerationPage(
        repository:timetable,yearId:widget.yearId,revision:revision,
        existing:rows.map((d)=>d.data()!).toList(),demands:demands,
        teacherNames:{for(final a in staff.values)a.id:_teacherLabel(a.id)},
      )));
      await _load();
    });
  }
  List<SyllabusRecord> get _visible=>rows.where((d)=>(_classFilter.isEmpty||d.data()?['classId']==_classFilter)&&(_teacherFilter.isEmpty||d.data()?['staffId']==_teacherFilter)).toList();
  Future<void> _print()async{
    await _run(()async{
      // Preserve the user's exact filters even if a class/teacher no longer
      // has periods after refreshing; never broaden a requested export.
      final classFilter=_classFilter,teacherFilter=_teacherFilter;
      await _load();
      final selected=rows.where((d)=>(classFilter.isEmpty||d.data()?['classId']==classFilter)&&(teacherFilter.isEmpty||d.data()?['staffId']==teacherFilter)).toList();
      if(selected.isEmpty)throw StateError('No published periods match the current timetable filters.');
      final staffNames=<String,String>{for(final doc in selected)syllabusText(doc.data()?['staffId']):_teacherLabel(syllabusText(doc.data()?['staffId']))};
      final teacherReport=widget.role=='teacher'||teacherFilter.isNotEmpty;
      final scope=widget.role=='teacher'?_teacherLabel(widget.staffId):teacherFilter.isNotEmpty?_teacherLabel(teacherFilter):'';
      final bytes=await AcademicPrintDocuments.timetable(selected.map((d)=>d.data()!).toList(),widget.year,teacherNames:staffNames,scope:scope,groupByClass:!teacherReport);
      if(!mounted)return;
      await Navigator.push<void>(context,MaterialPageRoute(builder:(_)=>SchoolPrintWizard(bytes:bytes,name:'Weekly timetable - '+syllabusText(widget.year['title']))));
    });
  }
  Future<void> _edit([SyllabusRecord? record])async{
    final old=record?.data();
    String? id=old?['assignmentId'] as String?;
    if(!assignments.any((a)=>a.id==id))id=null;
    int day=old?['weekday'] as int? ?? 1;
    int start=old?['startMinute'] as int? ?? 480,end=old?['endMinute'] as int? ?? 520;
    final value=await showDialog<SyllabusData>(context:context,builder:(ctx)=>StatefulBuilder(builder:(context,update)=>AlertDialog(
      scrollable:true,title:const Text('Teaching period'),content:SizedBox(width:480,child:Column(mainAxisSize:MainAxisSize.min,children:[
        DropdownButtonFormField<String>(initialValue:id,isExpanded:true,itemHeight:null,menuMaxHeight:420,
          style:Theme.of(context).textTheme.bodySmall?.copyWith(fontSize:13),
          decoration:const InputDecoration(labelText:'Class / subject / teacher',isDense:true),
          selectedItemBuilder:(context)=>[for(final a in assignments)Align(alignment:Alignment.centerLeft,child:Text(a.className+' · '+a.subject+' · '+_teacherName(a.staffId),maxLines:2,overflow:TextOverflow.ellipsis))],
          items:[for(final a in assignments)DropdownMenuItem(value:a.id,child:Padding(padding:const EdgeInsets.symmetric(vertical:6),child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(a.className+' · '+a.subject,style:const TextStyle(fontSize:13,fontWeight:FontWeight.w600),maxLines:2,overflow:TextOverflow.ellipsis),
            Text(_teacherLabel(a.staffId),style:Theme.of(context).textTheme.bodySmall?.copyWith(fontSize:11),maxLines:2,overflow:TextOverflow.ellipsis),
          ])))],onChanged:(v)=>update(()=>id=v)),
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
  @override Widget build(BuildContext context){
    final compact=MediaQuery.sizeOf(context).width<600;
    final visible=_visible;
    final classNames={for(final d in rows)syllabusText(d.data()?['classId']):syllabusText(d.data()?['className'])};
    final teacherIds={for(final d in rows)syllabusText(d.data()?['staffId'])};
    return Scaffold(appBar:AppBar(title:Text('Weekly timetable',style:TextStyle(fontSize:compact?18:22)),actions:[IconButton(tooltip:'Refresh',onPressed:busy?null:()=>_run(_load),icon:const Icon(Icons.refresh))]),body:ListView(padding:EdgeInsets.all(compact?10:16),children:[
    Text(syllabusText(widget.year['title'])),Text(widget.role=='teacher'?'Your assigned teaching periods · Pakistan school time':widget.role=='parent'?'Your child’s class timetable · Pakistan school time':'Recurring weekly teaching periods · Pakistan school time'),
    if(visible.isNotEmpty)OutlinedButton.icon(onPressed:busy?null:_print,icon:const Icon(Icons.picture_as_pdf_outlined,size:18),label:const Text('Print / Save PDF')),
    if(editable)Wrap(spacing:8,runSpacing:6,children:[
      FilledButton.icon(onPressed:busy?null:_generate,icon:const Icon(Icons.auto_awesome,size:18),label:const Text('Generate timetable')),
      OutlinedButton.icon(onPressed:busy||assignments.isEmpty?null:()=>_edit(),icon:const Icon(Icons.add,size:18),label:const Text('Add period')),
    ]),
    if(admin&&rows.isNotEmpty)Wrap(spacing:8,runSpacing:6,children:[
      SizedBox(width:compact?MediaQuery.sizeOf(context).width-20:250,child:DropdownButtonFormField<String>(
        key:ValueKey('class-'+_classFilter),initialValue:_classFilter,isExpanded:true,decoration:const InputDecoration(labelText:'Class filter',isDense:true),
        style:Theme.of(context).textTheme.bodySmall,items:[const DropdownMenuItem(value:'',child:Text('All classes')),for(final e in classNames.entries)DropdownMenuItem(value:e.key,child:Text(e.value,overflow:TextOverflow.ellipsis))],
        onChanged:(v)=>setState(()=>_classFilter=v??''))),
      SizedBox(width:compact?MediaQuery.sizeOf(context).width-20:250,child:DropdownButtonFormField<String>(
        key:ValueKey('staff-'+_teacherFilter),initialValue:_teacherFilter,isExpanded:true,decoration:const InputDecoration(labelText:'Teacher filter',isDense:true),
        style:Theme.of(context).textTheme.bodySmall,items:[const DropdownMenuItem(value:'',child:Text('All teachers')),for(final id in teacherIds)DropdownMenuItem(value:id,child:Text(_teacherLabel(id),overflow:TextOverflow.ellipsis))],
        onChanged:(v)=>setState(()=>_teacherFilter=v??''))),
    ]),
    if(busy)const LinearProgressIndicator(),if(error!=null)Text(error!),
    if(rows.isEmpty&&!busy&&error==null)const Text('No timetable periods published for this view.'),
    if(rows.isNotEmpty&&visible.isEmpty&&!busy)const Text('No periods match the selected filters.'),
    for(var day=1;day<=7;day++)if(visible.any((d)=>d.data()?['weekday']==day))Card(child:ExpansionTile(initiallyExpanded:true,title:Text(_days[day-1]),children:[
      for(final doc in visible.where((d)=>d.data()?['weekday']==day))ListTile(dense:compact,title:Text(syllabusText(doc.data()?['subject'])+' · '+syllabusText(doc.data()?['className']),style:TextStyle(fontSize:compact?13:15)),subtitle:Text(timetableClock(doc.data()!['startMinute'] as int)+' – '+timetableClock(doc.data()!['endMinute'] as int)+(' · '+_teacherLabel(syllabusText(doc.data()?['staffId']))),style:TextStyle(fontSize:compact?11:13)),
        onTap:editable&&!busy?()=>_edit(doc):null,trailing:editable?IconButton(onPressed:busy?null:()=>_delete(doc),icon:const Icon(Icons.delete_outline)):null),
    ])),
  ]));
  }
}
