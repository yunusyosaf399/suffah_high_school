import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../data/syllabus_repository.dart';
import '../data/school_repository.dart';
import '../data/class_subject_repository.dart';
import '../data/staff_repository.dart';
import '../data/school_errors.dart';
import 'school_tab_motion.dart';

String _s(dynamic v)=>syllabusText(v);
Widget _field(TextEditingController c,String label,{int lines=1})=>Padding(
  padding:const EdgeInsets.only(bottom:10),child:TextField(controller:c,maxLines:lines,
  decoration:InputDecoration(labelText:label,border:const OutlineInputBorder())));
Widget _notice(String text)=>Card(child:Padding(padding:const EdgeInsets.all(14),child:Text(text)));
const _kinds={'term':'Examination','test':'Test','assignment':'Assignment','homework':'Homework'};

class SyllabusPage extends StatefulWidget{
  const SyllabusPage({super.key,required this.role,this.staffId='',this.studentId=''});
  final String role,staffId,studentId;
  @override State<SyllabusPage> createState()=>_SyllabusPageState();
}
class _SyllabusPageState extends State<SyllabusPage>{
  late final _repo=SyllabusRepository();
  bool get admin=>['owner','principal'].contains(widget.role);
  bool get teacher=>widget.role=='teacher';
  List<SyllabusRecord> years=[],plans=[];
  final progressBySubject=<String,Set<String>>{};
  List<SchoolClass> classes=[];
  List<ClassSubject> subjects=[];
  List<TeacherAssignment> assignments=[];
  String? y,c,error;
  bool busy=false;
  SyllabusData? get year=>years.where((d)=>d.id==y).firstOrNull?.data();
  bool get editable=>admin&&year!=null&&year!['status']!='archived';
  Map<String,String> get options=>admin?{for(final a in classes)a.id:a.label}:teacher?
    {for(final a in assignments)a.classId:a.className.isEmpty?a.classId:a.className}:
    {if(c!=null)c!:'Current class'};
  @override void initState(){super.initState();_load();}
  Future<void> _run(Future<void> Function() work)async{
    if(busy)return;setState((){busy=true;error=null;});
    try{await work();}catch(e){if(mounted)setState(()=>error=schoolErrorMessage(e));}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> _load()=>_run(()async{
    years=(await _repo.list(_repo.years)).toList();
    years.sort((a,b)=>_s(b.data()?['start']).compareTo(_s(a.data()?['start'])));
    if(admin){classes=await _repo.classes();}
    else if(teacher){assignments=await _repo.assignments(widget.staffId);}
    else{c=await _repo.parentClass(widget.studentId);}
    if(!years.any((d)=>d.id==y))y=years.where((d)=>d.data()?['status']=='active').firstOrNull?.id??years.firstOrNull?.id;
    if(!options.containsKey(c))c=options.keys.firstOrNull;
    await _plans();
  });
  Future<void> _plans()async{
    plans=[];subjects=[];progressBySubject.clear();
    if(c==null||y==null)return;
    final ref=_repo.plans(c!,y!);
    if(admin){
      subjects=await _repo.subjects(c!);plans=(await _repo.list(ref)).toList();
      await Future.wait(plans.where((d)=>d.data()?['published']==true).map((d)async{
        final p=(await _repo.get(d.reference.collection('progress').doc('current'))).data();
        progressBySubject[d.id]=(p?['completed'] as List? ?? []).whereType<String>().toSet();
      }));
    }else if(teacher){
      for(final id in assignments.where((a)=>a.classId==c).map((a)=>a.subjectId).toSet()){
        try{final d=await _repo.get(ref.doc(id));if(d.exists)plans.add(d);}
        on FirebaseException catch(e){if(e.code!='permission-denied')rethrow;}
      }
    }else{plans=(await _repo.list(ref.where('published',isEqualTo:true))).toList();}
    plans.sort((a,b)=>_s(a.data()?['subject']).compareTo(_s(b.data()?['subject'])));
  }
  Future<void> _year([SyllabusRecord? d])async{
    final value=await showDialog<SyllabusData>(context:context,builder:(_)=>_YearDialog(initial:d?.data()));
    if(value==null||!mounted)return;
    await _run(()async{
      final ref=d?.reference??_repo.years.doc();
      await _repo.save(ref,value);y=ref.id;years=await _repo.list(_repo.years);await _plans();
    });
  }
  Future<void> _create(ClassSubject subject)async{
    final base=<String,dynamic>{'classId':c,'yearId':y,'subjectId':subject.id,'subject':subject.name,'className':options[c]};
    final saved=await Navigator.push<bool>(context,MaterialPageRoute(builder:(_)=>_PlanEditor(repo:_repo,
      ref:_repo.plans(c!,y!).doc(subject.id),base:base,year:year!,years:years)));
    if(saved==true&&mounted)await _run(_plans);
  }
  Future<void> _open(SyllabusRecord d)async{
    await Navigator.push<bool>(context,MaterialPageRoute(builder:(_)=>_PlanPage(
      repo:_repo,record:d,year:year!,years:years,admin:admin,teacher:teacher)));
    if(mounted)await _run(_plans);
  }
  @override Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:const Text('Syllabus & Planning'),actions:[
      IconButton(tooltip:'Refresh syllabus',onPressed:busy?null:_load,icon:const Icon(Icons.refresh)),
    ]),
    body:SafeArea(child:Column(children:[
      if(busy)const LinearProgressIndicator(),
      Expanded(child:ListView(padding:const EdgeInsets.all(16),children:[
        Text('Academic planning',style:Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height:12),
        if(admin)Wrap(spacing:8,runSpacing:8,children:[
          FilledButton.icon(onPressed:busy?null:()=>_year(),icon:const Icon(Icons.add),label:const Text('Academic year')),
          if(editable)OutlinedButton(onPressed:busy?null:()=>_year(years.firstWhere((d)=>d.id==y)),child:const Text('Edit year / terms')),
        ]),
        const SizedBox(height:12),
        DropdownButtonFormField<String>(key:ValueKey(y),initialValue:y,isExpanded:true,
          decoration:const InputDecoration(labelText:'Academic year'),
          items:[for(final d in years)DropdownMenuItem(value:d.id,child:Text(_s(d.data()?['title'])+' · '+_s(d.data()?['status']),overflow:TextOverflow.ellipsis))],
          onChanged:busy?null:(v)=>_run(()async{y=v;await _plans();})),
        if(year!=null)Padding(padding:const EdgeInsets.symmetric(vertical:8),child:Text(_s(year!['start'])+' – '+_s(year!['end'])+' | '+(year!['terms'] as List? ?? []).join(' / '))),
        if(options.isNotEmpty)DropdownButtonFormField<String>(key:ValueKey(c),initialValue:c,isExpanded:true,
          decoration:const InputDecoration(labelText:'Class & section'),
          items:[for(final e in options.entries)DropdownMenuItem(value:e.key,child:Text(e.value,overflow:TextOverflow.ellipsis))],
          onChanged:busy||widget.role=='parent'?null:(v)=>_run(()async{c=v;await _plans();})),
        if(error!=null)_notice(error!),
        if(!busy&&years.isEmpty)_notice(admin?'Create an academic year first.':'No academic year available.'),
        if(!busy&&options.isEmpty)_notice('No class assigned to this account.'),
        const SizedBox(height:16),
        Text('Subject syllabuses',style:Theme.of(context).textTheme.titleLarge),
        if(admin)Text(plans.length.toString()+' plans · '+plans.where((d)=>d.data()?['published']==true).length.toString()+' published'),
        if(admin&&progressBySubject.isNotEmpty)Card(child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          const Text('Teaching progress by subject',style:TextStyle(fontWeight:FontWeight.bold)),
          for(final d in plans.where((d)=>progressBySubject.containsKey(d.id)))...[
            const SizedBox(height:10),
            Row(children:[Expanded(child:Text(_s(d.data()?['subject']))),Text((syllabusCompletion(syllabusRows(d.data()?['topics']),progressBySubject[d.id]!)*100).round().toString()+'%')]),
            const SizedBox(height:5),LinearProgressIndicator(value:syllabusCompletion(syllabusRows(d.data()?['topics']),progressBySubject[d.id]!)),
          ],
        ]))),
        if(!busy&&plans.isEmpty)_notice('No syllabus for this selection.'),
        for(final d in plans)Card(child:ListTile(leading:const Icon(Icons.menu_book_outlined),
          title:Text(_s(d.data()?['subject'])),subtitle:Text(syllabusRows(d.data()?['topics']).length.toString()+' topics · '+(d.data()?['published']==true?'Published':'Draft')),
          trailing:const Icon(Icons.chevron_right),onTap:busy?null:()=>_open(d))),
        if(editable&&classes.any((a)=>a.id==c&&a.active))...[
          const SizedBox(height:12),Text('Create missing subject plans',style:Theme.of(context).textTheme.titleMedium),
          for(final subject in subjects.where((a)=>a.active&&!plans.any((d)=>d.id==a.id)))Card(child:ListTile(
            title:Text(subject.name),trailing:IconButton(tooltip:'Create syllabus',icon:const Icon(Icons.add_circle_outline),onPressed:busy?null:()=>_create(subject)))),
          if(subjects.isEmpty)_notice('Add subjects in Classes & sections first.'),
        ],
      ])),
    ])));
}
class _YearDialog extends StatefulWidget{
  const _YearDialog({this.initial});final SyllabusData? initial;
  @override State<_YearDialog> createState()=>_YearDialogState();
}
class _YearDialogState extends State<_YearDialog>{
  late final title=TextEditingController(text:_s(widget.initial?['title']));
  late final start=TextEditingController(text:_s(widget.initial?['start']));
  late final end=TextEditingController(text:_s(widget.initial?['end']));
  late final terms=TextEditingController(text:(widget.initial?['terms'] as List? ?? []).join('\n'));
  late String status=_s(widget.initial?['status']).isEmpty?'planning':_s(widget.initial?['status']);
  String? error;
  @override void dispose(){for(final c in [title,start,end,terms]){c.dispose();}super.dispose();}
  Future<void> _date(TextEditingController c)async{
    final d=await showDatePicker(context:context,initialDate:DateTime.tryParse(c.text)??DateTime.now(),firstDate:DateTime(2000),lastDate:DateTime(2100));
    if(d!=null&&mounted)setState(()=>c.text=syllabusDate(d));
  }
  Future<void> _save()async{
    final a=DateTime.tryParse(start.text),b=DateTime.tryParse(end.text);
    final list=terms.text.split('\n').map((v)=>v.trim()).where((v)=>v.isNotEmpty).toSet().toList();
    if(title.text.trim().isEmpty||title.text.length>80||a==null||b==null||!b.isAfter(a)||list.length>20||list.any((v)=>v.length>80)){
      setState(()=>error='Enter a title, valid dates and up to 20 terms.');return;
    }
    if(status=='archived'){
      final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Archive academic year?'),content:const Text('This permanently locks the year, curriculum and progress.'),actions:[
        TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Archive'))]));
      if(ok!=true||!mounted)return;
    }
    if(mounted)Navigator.pop(context,{'title':title.text.trim(),'start':syllabusDate(a),'end':syllabusDate(b),'terms':list,'status':status});
  }
  @override Widget build(BuildContext context)=>AlertDialog(scrollable:true,title:const Text('Academic year'),content:SizedBox(width:420,child:Column(mainAxisSize:MainAxisSize.min,children:[
    _field(title,'Year name (e.g. 2026–2027)'),
    for(final pair in [(start,'Start date'),(end,'End date')])Padding(padding:const EdgeInsets.only(bottom:10),child:TextField(controller:pair.$1,readOnly:true,onTap:()=>_date(pair.$1),decoration:InputDecoration(labelText:pair.$2,suffixIcon:const Icon(Icons.calendar_today)))),
    _field(terms,'Terms (one per line)',lines:4),
    DropdownButtonFormField<String>(initialValue:status,decoration:const InputDecoration(labelText:'Status'),items:[for(final v in ['planning','active','archived'])DropdownMenuItem(value:v,child:Text(v))],onChanged:(v)=>setState(()=>status=v!)),
    if(error!=null)Text(error!),
  ])),actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Cancel')),FilledButton(onPressed:_save,child:const Text('Save year'))]);
}
class _PlanEditor extends StatefulWidget{
  const _PlanEditor({required this.repo,required this.ref,required this.base,required this.year,required this.years});
  final SyllabusRepository repo;final DocumentReference<SyllabusData> ref;
  final SyllabusData base,year;final List<SyllabusRecord> years;
  @override State<_PlanEditor> createState()=>_PlanEditorState();
}
class _PlanEditorState extends State<_PlanEditor>{
  late final book=TextEditingController(text:_s(widget.base['book']));
  late List<SyllabusData> topics=syllabusRows(widget.base['topics']);
  bool busy=false;String? error;
  @override void dispose(){book.dispose();super.dispose();}
  Future<void> _topic([int? i])async{
    final value=await showDialog<SyllabusData>(context:context,builder:(_)=>_TopicDialog(initial:i==null?null:topics[i],year:widget.year));
    if(value!=null&&mounted)setState((){
      if(i==null){topics.add({...value,'id':widget.repo.db.collection('syllabus_topic_ids').doc().id});}
      else{topics[i]={...value,'id':topics[i]['id']};}
    });
  }
  Future<void> _copy()async{
    final y=await showDialog<String>(context:context,builder:(ctx)=>SimpleDialog(title:const Text('Copy from previous year'),children:[
      for(final d in widget.years.where((d)=>d.id!=widget.base['yearId']))SimpleDialogOption(onPressed:()=>Navigator.pop(ctx,d.id),child:Text(_s(d.data()?['title']))),
    ]));
    if(y==null||!mounted)return;setState(()=>busy=true);
    try{
      final d=(await widget.repo.get(widget.repo.plans(_s(widget.base['classId']),y).doc(_s(widget.base['subjectId'])))).data();
      if(d==null)throw StateError('No previous syllabus for this subject.');
      if(mounted)setState((){book.text=_s(d['book']);topics=syllabusRows(d['topics']).map((v)=>{...v,'due':'','term':''}).toList();error=null;});
    }catch(e){if(mounted)setState(()=>error=schoolErrorMessage(e));}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> _save(bool publish)async{
    if(topics.isEmpty||topics.length>100||book.text.length>200){setState(()=>error='Add 1–100 topics and a textbook name up to 200 characters.');return;}
    if(publish){
      final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Publish syllabus?'),content:const Text('Teachers and parents can view it. Published curriculum is locked to preserve history.'),actions:[
        TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Publish'))]));
      if(ok!=true||!mounted)return;
    }
    setState((){busy=true;error=null;});
    try{
      await widget.repo.save(widget.ref,{for(final k in ['classId','yearId','subjectId','subject','className'])k:widget.base[k],
        'book':book.text.trim(),'topics':topics,'published':publish});
      if(mounted)Navigator.pop(context,true);
    }catch(e){if(mounted)setState(()=>error=schoolErrorMessage(e));}
    finally{if(mounted)setState(()=>busy=false);}
  }
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:Text(_s(widget.base['subject'])+' syllabus')),body:SafeArea(child:ListView(padding:const EdgeInsets.all(16),children:[
    if(busy)const LinearProgressIndicator(),
    Text(_s(widget.base['className'])+' · '+_s(widget.year['title'])),
    const SizedBox(height:10),_field(book,'Textbook / reference'),
    if(topics.isEmpty&&widget.years.length>1)OutlinedButton.icon(onPressed:busy?null:_copy,icon:const Icon(Icons.copy),label:const Text('Copy previous year')),
    for(var i=0;i<topics.length;i++)Card(child:ListTile(title:Text(_s(topics[i]['chapter'])+' — '+_s(topics[i]['topic'])),subtitle:Text(_s(topics[i]['periods'])+' periods · '+_s(topics[i]['due'])),onTap:busy?null:()=>_topic(i),trailing:IconButton(onPressed:busy?null:()=>setState(()=>topics.removeAt(i)),icon:const Icon(Icons.delete_outline)))),
    OutlinedButton.icon(onPressed:busy||topics.length>=100?null:()=>_topic(),icon:const Icon(Icons.add),label:const Text('Add chapter / topic')),
    if(error!=null)_notice(error!),
    Wrap(spacing:8,runSpacing:8,children:[
      OutlinedButton(onPressed:busy?null:()=>_save(false),child:const Text('Save draft')),
      FilledButton(onPressed:busy?null:()=>_save(true),child:const Text('Publish syllabus')),
    ]),
  ])));
}
class _TopicDialog extends StatefulWidget{
  const _TopicDialog({this.initial,required this.year});
  final SyllabusData? initial;final SyllabusData year;
  @override State<_TopicDialog> createState()=>_TopicDialogState();
}
class _TopicDialogState extends State<_TopicDialog>{
  late final fields={for(final k in ['chapter','topic','pages','objective','periods','due'])k:TextEditingController(text:_s(widget.initial?[k]??(k=='periods'?1:'')))};
  late String term=_s(widget.initial?['term']);
  String? error;
  @override void dispose(){for(final c in fields.values)c.dispose();super.dispose();}
  void _save(){
    final n=int.tryParse(fields['periods']!.text),d=fields['due']!.text.trim();
    if(fields['chapter']!.text.trim().isEmpty||fields['topic']!.text.trim().isEmpty||fields.values.any((c)=>c.text.length>500)||n==null||n<1||n>300||
      (d.isNotEmpty&&(DateTime.tryParse(d)==null||d.compareTo(_s(widget.year['start']))<0||d.compareTo(_s(widget.year['end']))>0))){
      setState(()=>error='Enter chapter, topic, 1–300 periods and a planned date within the year (YYYY-MM-DD).');return;
    }
    Navigator.pop(context,{for(final e in fields.entries)e.key:e.value.text.trim(),'periods':n,'term':term});
  }
  @override Widget build(BuildContext context)=>AlertDialog(scrollable:true,title:const Text('Chapter / topic'),content:SizedBox(width:420,child:Column(mainAxisSize:MainAxisSize.min,children:[
    for(final e in const {'chapter':'Chapter / unit','topic':'Topic','pages':'Textbook pages','objective':'Learning objectives','periods':'Teaching periods','due':'Planned completion (YYYY-MM-DD)'}.entries)_field(fields[e.key]!,e.value,lines:e.key=='objective'?2:1),
    DropdownButtonFormField<String>(initialValue:(widget.year['terms'] as List? ?? []).contains(term)?term:'',decoration:const InputDecoration(labelText:'Term'),items:[const DropdownMenuItem(value:'',child:Text('Not assigned')),for(final t in (widget.year['terms'] as List? ?? []).whereType<String>().toSet())DropdownMenuItem(value:t,child:Text(t))],onChanged:(v)=>setState(()=>term=v??'')),
    if(error!=null)Text(error!),
  ])),actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Cancel')),FilledButton(onPressed:_save,child:const Text('Save topic'))]);
}
class _PlanPage extends StatefulWidget{
  const _PlanPage({required this.repo,required this.record,required this.year,required this.years,required this.admin,required this.teacher});
  final SyllabusRepository repo;final SyllabusRecord record;
  final SyllabusData year;final List<SyllabusRecord> years;final bool admin,teacher;
  @override State<_PlanPage> createState()=>_PlanPageState();
}
class _PlanPageState extends State<_PlanPage>{
  SyllabusData get plan=>widget.record.data()!;
  List<SyllabusData> get topics=>syllabusRows(plan['topics']);
  bool get published=>plan['published']==true;
  bool get open=>widget.year['status']!='archived';
  bool get progressAccess=>widget.admin||widget.teacher;
  final note=TextEditingController();Set<String> done={};
  List<SyllabusRecord> assessments=[];
  bool busy=false,ready=false;String? error;
  @override void initState(){super.initState();if(published)_load();}
  @override void dispose(){note.dispose();super.dispose();}
  Future<void> _run(Future<void> Function() f)async{
    if(busy)return;setState((){busy=true;error=null;});
    try{await f();}catch(e){if(mounted)setState(()=>error=schoolErrorMessage(e));}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> _load()=>_run(()async{
    if(progressAccess){
      final d=(await widget.repo.get(widget.record.reference.collection('progress').doc('current'))).data();
      if(!mounted)return;
      done=(d?['completed'] as List? ?? []).whereType<String>().toSet();note.text=_s(d?['note']);ready=true;
    }
    assessments=(await widget.repo.list(widget.record.reference.collection('assessments'))).toList();
    assessments.sort((a,b)=>_s(a.data()?['date']).compareTo(_s(b.data()?['date'])));
  });
  Future<void> _edit()async{
    final saved=await Navigator.push<bool>(context,MaterialPageRoute(builder:(_)=>_PlanEditor(repo:widget.repo,ref:widget.record.reference,base:plan,year:widget.year,years:widget.years)));
    if(saved==true&&mounted)Navigator.pop(context,true);
  }
  Future<void> _assessment()async{
    final data=await showDialog<SyllabusData>(context:context,builder:(_)=>_AssessmentDialog(topics:topics,year:widget.year));
    if(data==null||!mounted)return;
    await _run(()async{await widget.repo.addAssessment(widget.record.reference,data);assessments=await widget.repo.list(widget.record.reference.collection('assessments'));});
  }
  Widget _topic(SyllabusData t)=>Card(child:ListTile(title:Text(_s(t['chapter'])+' — '+_s(t['topic'])),subtitle:Text([
    _s(t['term']),if(_s(t['due']).isNotEmpty)'Due '+_s(t['due']),_s(t['periods'])+' periods',
    if(_s(t['pages']).isNotEmpty)'Pages '+_s(t['pages']),_s(t['objective'])
  ].where((v)=>v.isNotEmpty).join(' · '))));
  Widget _teachingPlan(BuildContext context){
    final groups=<String,List<SyllabusData>>{};
    for(final t in topics){
      final due=_s(t['due']);
      final month=due.length>=7?due.substring(0,7):'Unscheduled';
      groups.putIfAbsent(month,()=>[]).add(t);
    }
    final months=groups.keys.toList()..sort();
    final today=syllabusDate(DateTime.now());
    return ListView(padding:const EdgeInsets.all(16),children:[
      const Text('Monthly teaching plan',style:TextStyle(fontWeight:FontWeight.bold)),
      const SizedBox(height:8),
      for(final month in months)Card(child:ExpansionTile(
        initiallyExpanded:true,
        title:Text(month),
        subtitle:Text(groups[month]!.fold<int>(0,(n,t)=>n+(t['periods'] as int? ?? 1)).toString()+' planned periods'),
        children:[for(final t in groups[month]!)ListTile(
          title:Text(_s(t['chapter'])+' — '+_s(t['topic'])),
          subtitle:Text([_s(t['term']),_s(t['due']),_s(t['periods'])+' periods'].where((v)=>v.isNotEmpty).join(' · ')),
          trailing:progressAccess&&ready?Text(done.contains(t['id'])?'Completed':
            _s(t['due']).isNotEmpty&&_s(t['due']).compareTo(today)<0?'Overdue':'Planned'):null,
        )],
      )),
    ]);
  }
  @override Widget build(BuildContext context)=>DefaultTabController(length:progressAccess?4:3,animationDuration:schoolTabDuration,child:Scaffold(
    appBar:AppBar(title:Text(_s(plan['subject'])),bottom:TabBar(isScrollable:true,tabs:[const Tab(text:'Curriculum'),const Tab(text:'Teaching plan'),const Tab(text:'Assessments'),if(progressAccess)const Tab(text:'Teaching progress')]),actions:[
      if(widget.admin&&!published&&open)IconButton(tooltip:'Edit draft',onPressed:busy?null:_edit,icon:const Icon(Icons.edit)),
    ]),
    body:SafeArea(child:Column(children:[
      if(busy)const LinearProgressIndicator(),
      if(error!=null)Padding(padding:const EdgeInsets.all(8),child:Row(children:[Expanded(child:Text(error!)),TextButton(onPressed:busy?null:_load,child:const Text('Retry'))])),
      Expanded(child:TabBarView(physics:const SchoolTabPhysics(),children:[
        ListView(padding:const EdgeInsets.all(16),children:[
          Text(_s(plan['className'])+' · '+_s(widget.year['title'])+' · '+(published?'Published':'Draft')),
          if(_s(plan['book']).isNotEmpty)Text('Textbook: '+_s(plan['book'])),
          for(final t in topics)_topic(t),
        ]),
        _teachingPlan(context),
        ListView(padding:const EdgeInsets.all(16),children:[
          if(!published)_notice('Publish the curriculum before creating assessment coverage.'),
          if(published&&widget.admin&&open)FilledButton.icon(onPressed:busy?null:_assessment,icon:const Icon(Icons.add),label:const Text('Plan assessment coverage')),
          if(assessments.isEmpty)_notice('No assessment coverage published yet.'),
          for(final a in assessments)Card(child:ExpansionTile(title:Text(_s(a.data()?['title'])),subtitle:Text((_kinds[a.data()?['kind']]??'Assessment')+' · '+_s(a.data()?['date'])),children:[for(final t in syllabusRows(a.data()?['topics']))_topic(t)])),
          const Text('Coverage plans do not create exam schedules, marks or assignments. Use Examinations to conduct the assessment.'),
        ]),
        if(progressAccess)ListView(padding:const EdgeInsets.all(16),children:[
          if(!published)_notice('Publish the syllabus before recording progress.')
          else if(!ready)_notice('Progress has not loaded yet.')
          else ...[
            Text((syllabusCompletion(topics,done)*100).round().toString()+'% complete · weighted by teaching periods'),
            const SizedBox(height:8),LinearProgressIndicator(value:syllabusCompletion(topics,done)),
            for(final t in topics)CheckboxListTile(value:done.contains(t['id']),title:Text(_s(t['chapter'])+' — '+_s(t['topic'])),
              subtitle:Text(_s(t['periods'])+' periods'),onChanged:!open||busy?null:(v)=>setState((){if(v==true){done.add(_s(t['id']));}else{done.remove(_s(t['id']));}})),
            TextField(controller:note,enabled:open&&!busy,maxLength:2000,maxLines:3,decoration:const InputDecoration(labelText:'Teaching notes / proposed changes')),
            FilledButton(onPressed:!open||busy?null:()=>_run(()async{
              await widget.repo.save(widget.record.reference.collection('progress').doc('current'),{'completed':done.toList(),'note':note.text.trim(),'updatedBy':widget.repo.uid});
              if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Teaching progress saved.')));
            }),child:const Text('Save progress')),
          ],
        ]),
      ])),
    ]))));
}
class _AssessmentDialog extends StatefulWidget{
  const _AssessmentDialog({required this.topics,required this.year});
  final List<SyllabusData> topics;final SyllabusData year;
  @override State<_AssessmentDialog> createState()=>_AssessmentDialogState();
}
class _AssessmentDialogState extends State<_AssessmentDialog>{
  final title=TextEditingController(),date=TextEditingController();
  String kind='term';final selected=<String>{};String? error;
  @override void dispose(){title.dispose();date.dispose();super.dispose();}
  void _save(){
    final d=date.text.trim();
    if(title.text.trim().isEmpty||title.text.length>120||DateTime.tryParse(d)==null||d.compareTo(_s(widget.year['start']))<0||d.compareTo(_s(widget.year['end']))>0||selected.isEmpty){setState(()=>error='Enter title, date within the academic year and select topics.');return;}
    Navigator.pop(context,{'title':title.text.trim(),'kind':kind,'date':d,'topics':widget.topics.where((t)=>selected.contains(t['id'])).toList()});
  }
  @override Widget build(BuildContext context)=>AlertDialog(scrollable:true,title:const Text('Publish assessment syllabus'),content:SizedBox(width:460,child:Column(mainAxisSize:MainAxisSize.min,children:[
    _field(title,'Assessment title'),_field(date,'Planned date (YYYY-MM-DD)'),
    DropdownButtonFormField<String>(initialValue:kind,items:[for(final e in _kinds.entries)DropdownMenuItem(value:e.key,child:Text(e.value))],onChanged:(v)=>setState(()=>kind=v!)),
    for(final t in widget.topics)CheckboxListTile(title:Text(_s(t['chapter'])+' — '+_s(t['topic'])),value:selected.contains(t['id']),onChanged:(v)=>setState((){if(v==true){selected.add(_s(t['id']));}else{selected.remove(_s(t['id']));}})),
    if(error!=null)Text(error!),
  ])),actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Cancel')),FilledButton(onPressed:_save,child:const Text('Publish coverage'))]);
}
