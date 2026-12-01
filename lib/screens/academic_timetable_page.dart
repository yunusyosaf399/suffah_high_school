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
  TimetableSchedule? schedule;
  List<TimetableSchedule> archived=[];
  bool get daily=>schedule?.daily==true;
  bool get canCreate=>editable&&(schedule==null||schedule?.id=='legacy'&&rows.isEmpty);
  List<TeacherAssignment> assignments=[];
  Map<String,StaffMember> staff={};
  String _classFilter='',_teacherFilter='';
  String _teacherName(String id){final member=staff[id];return member==null||member.fullName.trim().isEmpty?id:member.fullName;}
  String _teacherLabel(String id){if(widget.role=='teacher'&&id==widget.staffId&&widget.teacherName.isNotEmpty)return widget.teacherName+' · '+id;final member=staff[id];return member==null||member.fullName.trim().isEmpty?id:member.fullName+' · '+member.staffNo;}
  @override void initState(){super.initState();_run(_load);}
  Future<void> _load()async{
    if(widget.role=='teacher'&&widget.staffId.isEmpty||widget.role=='parent'&&widget.classId.isEmpty)throw StateError('No verified teaching or child class assignment.');
    rows=[];schedule=await timetable.active(widget.yearId);
    rows=await timetable.load(widget.yearId,staffId:widget.role=='teacher'?widget.staffId:null,classId:widget.role=='parent'?widget.classId:null);
    if((await timetable.active(widget.yearId))?.id!=schedule?.id){rows=[];throw StateError('Timetable changed. Refresh.');}
    if(admin){
      archived=await timetable.archives(widget.yearId);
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
  Future<void> _createSchedule()async{
    String mode='daily';final days=<int>{1,2,3,4,5,6};
    bool half=true;int friday=720;
    final choice=await showDialog<(String,Set<int>,int)>(context:context,builder:(ctx)=>StatefulBuilder(
      builder:(context,update)=>AlertDialog(scrollable:true,title:const Text('Choose timetable type'),
        content:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
          RadioGroup<String>(groupValue:mode,onChanged:(v){if(v!=null)update(()=>mode=v);},child:const Column(children:[
            RadioListTile(value:'daily',title:Text('Daily timetable'),subtitle:Text('One set of periods repeats on every selected school day.')),
            RadioListTile(value:'weekly',title:Text('Weekly timetable'),subtitle:Text('Different periods for each weekday.')),
          ])),
          if(mode=='daily')...[
            const Text('Working days'),
            Wrap(spacing:4,children:[for(var d=1;d<=7;d++)FilterChip(label:Text(_days[d-1].substring(0,3)),selected:days.contains(d),onSelected:(v)=>update((){if(v){days.add(d);}else{days.remove(d);}}))]),
            if(days.contains(5))...[
              SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('Friday half day'),value:half,onChanged:(v)=>update(()=>half=v)),
              if(half)OutlinedButton(onPressed:()async{
                final time=await showTimePicker(context:context,initialTime:TimeOfDay(hour:friday~/60,minute:friday%60));
                if(time!=null)update(()=>friday=time.hour*60+time.minute);
              },child:Text('Friday ends '+timetableClock(friday))),
            ],
          ],
          const Text('Only one timetable can be active in an academic year. Archive it before changing type.'),
        ]),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cancel')),
          FilledButton(onPressed:mode=='daily'&&(days.isEmpty||days.contains(5)&&half&&friday==0)?null:()=>Navigator.pop(ctx,(mode,Set<int>.of(days),mode=='daily'&&days.contains(5)&&half?friday:0)),child:const Text('Create timetable'))])));
    if(choice==null||!mounted)return;
    await _run(()async{
      await timetable.create(widget.yearId,mode:choice.$1,days:choice.$2,fridayEnd:choice.$3);
      await _load();
    });
  }
  Future<void> _archiveSchedule({bool delete=false,TimetableSchedule? target})async{
    final current=target??schedule;
    if(current==null)return;
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:Text(delete?'Delete timetable?':'Archive timetable?'),
      content:Text(delete?'This permanently removes the selected timetable periods. If deletion is interrupted, the timetable remains archived and can be retried. Student records, lessons and exam marks are not deleted.':'The timetable will stop appearing to teachers and parents. Its periods remain saved in history. You can then create a new daily or weekly timetable.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:Text(delete?'Delete':'Archive'))]));
    if(ok!=true||!mounted)return;
    await _run(()async{
      if(current.status=='active')await timetable.archive(widget.yearId,current);
      try{
        if(delete)await timetable.deleteArchived(widget.yearId,current);
      }finally{
        await _load();
      }
    });
  }
  Future<void> _generate()async{
    await _run(()async{
      final selected=schedule;if(selected==null)throw StateError('Create a timetable first.');
      final revision=await timetable.revision(widget.yearId,schedule:selected);
      await _load();
      final classes=(await repo.classes()).where((c)=>c.active).toList();
      final demands=<TimetableDemand>[];
      for(final c in classes){
        final subjects=(await repo.subjects(c.id)).where((s)=>s.active);
        for(final subject in subjects){
          demands.add(TimetableDemand(classId:c.id,className:c.label,subjectId:subject.id,subject:subject.name,
            weeklyPeriods:selected.daily?(subject.weeklyPeriods==0?0:(subject.weeklyPeriods/selected.days.length).ceil()):subject.weeklyPeriods,assignments:assignments.where((a)=>a.classId==c.id&&a.subjectId==subject.id).toList()));
        }
      }
      if(await timetable.revision(widget.yearId,schedule:selected)!=revision)throw StateError('Timetable changed. Refresh and retry.');
      if(!mounted)return;
      if(demands.isEmpty)throw StateError('Create active class subjects and teacher assignments first.');
      await Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>TimetableGenerationPage(
        repository:timetable,yearId:widget.yearId,revision:revision,schedule:selected,
        existing:rows.map((d)=>d.data()!).toList(),demands:demands,
        teacherNames:{for(final a in staff.values)a.id:_teacherLabel(a.id)},
      )));
      await _load();
    });
  }
  List<SyllabusRecord> get _visible=>rows.where((d)=>(_classFilter.isEmpty||d.data()?['classId']==_classFilter)&&(_teacherFilter.isEmpty||d.data()?['staffId']==_teacherFilter)).toList();
  Future<void> _print({bool all=false,TimetableSchedule? archive})async{
    await _run(()async{
      // Preserve the user's exact filters even if a class/teacher no longer
      // has periods after refreshing; never broaden a requested export.
      final classFilter=all?'':_classFilter,teacherFilter=all?'':_teacherFilter;
      await _load();
      final config=archive??schedule;
      if(config==null)throw StateError('No active timetable.');
      final source=archive==null?rows:await timetable.load(widget.yearId,archive:archive);
      final selected=source.where((d)=>(classFilter.isEmpty||d.data()?['classId']==classFilter)&&(teacherFilter.isEmpty||d.data()?['staffId']==teacherFilter)).toList();
      if(selected.isEmpty)throw StateError('No published periods match the current timetable filters.');
      final staffNames=<String,String>{for(final doc in selected)syllabusText(doc.data()?['staffId']):_teacherLabel(syllabusText(doc.data()?['staffId']))};
      final teacherReport=widget.role=='teacher'||teacherFilter.isNotEmpty;
      final scope=widget.role=='teacher'?_teacherLabel(widget.staffId):teacherFilter.isNotEmpty?_teacherLabel(teacherFilter):'';
      final bytes=await AcademicPrintDocuments.timetable(selected.map((d)=>d.data()!).toList(),widget.year,teacherNames:staffNames,scope:scope,groupByClass:!teacherReport,schedule:config);
      if(!mounted)return;
      await Navigator.push<void>(context,MaterialPageRoute(builder:(_)=>SchoolPrintWizard(bytes:bytes,name:config.label+' - '+syllabusText(widget.year['title']))));
    });
  }
  Future<void> _edit([SyllabusRecord? record])async{
    final old=record?.data();
    String? id=old?['assignmentId'] as String?;
    if(!assignments.any((a)=>a.id==id))id=null;
    final selected=schedule;if(selected==null)return;
    int day=selected.daily?1:old?['weekday'] as int? ?? 1;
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
        if(selected.daily)Text('Repeats on '+selected.recurrence),
        if(!selected.daily)DropdownButtonFormField<int>(initialValue:day,items:[for(var i=1;i<=7;i++)DropdownMenuItem(value:i,child:Text(_days[i-1]))],onChanged:(v)=>update(()=>day=v??1)),
        ListTile(title:Text('Start: '+timetableClock(start)),onTap:()async{final t=await showTimePicker(context:context,initialTime:TimeOfDay(hour:start~/60,minute:start%60));if(t!=null)update(()=>start=t.hour*60+t.minute);}),
        ListTile(title:Text('End: '+timetableClock(end)),onTap:()async{final t=await showTimePicker(context:context,initialTime:TimeOfDay(hour:(end~/60)%24,minute:end%60));if(t!=null)update(()=>end=t.hour*60+t.minute);}),
        if(end<=start)const Text('End time must be after start time.'),
      ])),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cancel')),FilledButton(onPressed:id==null||end<=start?null:(){
        final a=assignments.firstWhere((a)=>a.id==id);
        Navigator.pop(ctx,<String,dynamic>{'assignmentId':a.id,'staffId':a.staffId,'classId':a.classId,'className':a.className,'subjectId':a.subjectId,'subject':a.subject,'weekday':day,'startMinute':start,'endMinute':end});
      },child:const Text('Save'))])));
    if(value!=null&&mounted)await _run(()async{await timetable.save(widget.yearId,value,original:record,schedule:selected);await _load();});
  }
  Future<void> _delete(SyllabusRecord doc)async{
    final selected=schedule;if(selected==null)return;
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Remove period?'),content:const Text('Only the selected timetable changes. Lesson records and examination marks remain unchanged.'),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Remove'))]));
    if(ok==true&&mounted)await _run(()async{await timetable.remove(widget.yearId,doc,schedule:selected);await _load();});
  }
  @override Widget build(BuildContext context){
    final compact=MediaQuery.sizeOf(context).width<600;
    final visible=_visible;
    final classNames={for(final d in rows)syllabusText(d.data()?['classId']):syllabusText(d.data()?['className'])};
    final teacherIds={for(final d in rows)syllabusText(d.data()?['staffId'])};
    return Scaffold(appBar:AppBar(title:Text(schedule?.label??'Timetable',style:TextStyle(fontSize:compact?18:22)),actions:[IconButton(tooltip:'Refresh',onPressed:busy?null:()=>_run(_load),icon:const Icon(Icons.refresh))]),body:ListView(padding:EdgeInsets.all(compact?10:16),children:[
    Text(syllabusText(widget.year['title'])),
    if(schedule!=null)Text(schedule!.recurrence,style:const TextStyle(fontSize:12)),
    Text(widget.role=='teacher'?'Your assigned teaching periods · Pakistan school time':widget.role=='parent'?'Your child’s class timetable · Pakistan school time':'Recurring teaching periods · Pakistan school time'),
    if(rows.isNotEmpty)Wrap(spacing:8,runSpacing:6,children:[
      if(admin)OutlinedButton.icon(onPressed:busy?null:()=>_print(all:true),icon:const Icon(Icons.picture_as_pdf_outlined,size:18),label:const Text('Print all active classes')),
      if(visible.isNotEmpty)OutlinedButton.icon(onPressed:busy?null:()=>_print(),icon:const Icon(Icons.print_outlined,size:18),label:Text(admin?'Print filtered / Save PDF':'Print / Save PDF')),
    ]),
    if(canCreate)FilledButton.icon(onPressed:busy?null:_createSchedule,icon:const Icon(Icons.add),label:const Text('Choose daily or weekly timetable')),
    if(editable&&schedule!=null&&!canCreate)Wrap(spacing:8,runSpacing:6,children:[
      OutlinedButton.icon(onPressed:busy?null:()=>_archiveSchedule(),icon:const Icon(Icons.archive_outlined,size:18),label:const Text('Archive timetable')),
      OutlinedButton.icon(onPressed:busy?null:()=>_archiveSchedule(delete:true),icon:const Icon(Icons.delete_outline,size:18),label:const Text('Delete timetable')),
    ]),
    if(editable&&schedule!=null&&!canCreate)Wrap(spacing:8,runSpacing:6,children:[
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
    if(rows.isEmpty&&!busy&&error==null)Text(schedule==null?'No active timetable.':'No timetable periods published for this view.'),
    if(rows.isNotEmpty&&visible.isEmpty&&!busy)const Text('No periods match the selected filters.'),
    for(var day=1;day<=7;day++)if(visible.any((d)=>d.data()?['weekday']==day))Card(child:ExpansionTile(initiallyExpanded:true,title:Text(daily?'Daily repeating periods':_days[day-1]),children:[
      for(final doc in visible.where((d)=>d.data()?['weekday']==day))ListTile(dense:compact,title:Text(syllabusText(doc.data()?['subject'])+' · '+syllabusText(doc.data()?['className']),style:TextStyle(fontSize:compact?13:15)),subtitle:Text(timetableClock(doc.data()!['startMinute'] as int)+' – '+timetableClock(doc.data()!['endMinute'] as int)+(' · '+_teacherLabel(syllabusText(doc.data()?['staffId'])))+(daily&&schedule!.days.contains(5)&&!schedule!.actualDays(doc.data()!).contains(5)?' · Not on Friday':''),style:TextStyle(fontSize:compact?11:13)),
        onTap:editable&&!busy?()=>_edit(doc):null,trailing:editable?IconButton(onPressed:busy?null:()=>_delete(doc),icon:const Icon(Icons.delete_outline)):null),
    ])),
    if(admin&&archived.isNotEmpty)...[
      const Divider(),
      Text('Archived timetables',style:Theme.of(context).textTheme.titleMedium),
      for(final item in archived)Card(child:ListTile(
        dense:true,title:Text(item.label+' · '+(item.id=='legacy'?'Original':item.id.substring(0,6))),
        subtitle:Text(item.recurrence+' · Archived'),
        trailing:Wrap(spacing:0,children:[
          IconButton(tooltip:'Print archived PDF',onPressed:busy?null:()=>_print(all:true,archive:item),icon:const Icon(Icons.picture_as_pdf_outlined)),
          if(editable)IconButton(tooltip:'Permanently delete archived timetable',onPressed:busy?null:()=>_archiveSchedule(delete:true,target:item),icon:const Icon(Icons.delete_outline)),
        ]),
      )),
    ],
  ]));
  }
}
