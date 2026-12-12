import 'student_avatar.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../data/syllabus_repository.dart';
import 'package:flutter/material.dart';
import '../data/student_promotion_repository.dart';
import '../data/school_repository.dart';
import '../data/school_errors.dart';
import 'student_enrollment_history_page.dart';

class StudentPromotionPanel extends StatefulWidget {
  const StudentPromotionPanel({super.key,this.onChanged,this.onBusyChanged});
  final ValueChanged<bool>? onBusyChanged;
  final VoidCallback? onChanged;
  @override State<StudentPromotionPanel> createState()=>_StudentPromotionPanelState();
}
class _StudentPromotionPanelState extends State<StudentPromotionPanel>{
  late final _repo=StudentPromotionRepository();
  late Future<(List<SchoolClass>,List<StudentRecord>)> _data=_repo.loadPlacement();
  String? _from,_to;
  final _year=TextEditingController();
  List<QueryDocumentSnapshot<SyllabusData>> _sessions=[];
  bool _sessionsReady=false;
  String? _sessionError;
  @override void initState(){super.initState();_loadSessions();}
  Future<void> _loadSessions()async{
    try{
      final repo=SyllabusRepository();
      final rows=await repo.list(repo.years);
      if(!mounted)return;
      setState((){
        _sessions=rows;
        _sessionsReady=true;_sessionError=null;
        final preferred=rows.where((r)=>r.data()['status']=='active'&&StudentPromotionRepository.validYear(syllabusYearKey(r.data()['title']))).firstOrNull;
        if(preferred!=null)_year.text=syllabusYearKey(preferred.data()['title']);
      });
    }catch(e){if(mounted)setState(()=>_sessionError=schoolErrorMessage(e));}
  }
  bool get _validSession=>_sessionsReady&&StudentPromotionRepository.validYear(_year.text.trim())&&
    (_sessions.isEmpty||_sessions.any((r)=>r.data()['status']=='active'&&syllabusYearKey(r.data()['title'])==syllabusYearKey(_year.text)));
  String _term='Annual',_search='';
  final _selected=<String>{};
  bool _busy=false;
  String _progress='';
  final _failures=<String>[];
  @override void dispose(){_year.dispose();super.dispose();}
  void _reload(){setState((){_data=_repo.loadPlacement();_selected.clear();});}
  Future<void> _promote(List<SchoolClass> classes,List<StudentRecord> students)async{
    final from=_from,to=_to,year=_year.text.trim(),term=_term;
    if(from==null||to==null||from==to||!_validSession||_selected.isEmpty)return;
    final picked=students.where((s)=>s.classId==from&&s.active&&!s.isDraft&&_selected.contains(s.id)).toList();
    if(picked.isEmpty)return;
    final oldLabel=classes.firstWhere((c)=>c.id==from).label,newLabel=classes.firstWhere((c)=>c.id==to).label;
    final confirmed=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('Confirm promotion'),
      content:Text('Promote ${picked.length} student(s) from $oldLabel to $newLabel for $year · $term?\n\nExisting enrollment, attendance, fees and examination records will remain in history. No bills or payments will be generated.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Promote students'))],
    ));
    if(confirmed!=true||!mounted)return;
    setState((){_busy=true;_failures.clear();_progress='Preparing historical records…';});
    widget.onBusyChanged?.call(true);
    int done=0;
    try{
      final calendar=SyllabusRepository();
      final current=await calendar.list(calendar.years);
      if(current.isNotEmpty&&!current.any((r)=>r.data()['status']=='active'&&syllabusYearKey(r.data()['title'])==syllabusYearKey(year))){
        throw StateError('The selected session is no longer active. Refresh the academic calendar.');
      }
      final work=await _repo.loadClasswork(from);
      final op=_repo.operationId();
      for(final student in picked){
        if(!mounted)break;
        setState(()=>_progress='Processing ${done+_failures.length+1} of ${picked.length}: ${student.fullName}');
        try{
          await _repo.promote(studentId:student.id,fromClass:from,toClass:to,academicYear:year,term:term,operationId:op,classwork:work);
          done++;
          _selected.remove(student.id);
        }catch(e){_failures.add('${student.fullName}: ${schoolErrorMessage(e)}');}
      }
    }catch(e){_failures.add(schoolErrorMessage(e));}
    finally{
      if(mounted){
        setState((){_busy=false;_progress='$done of ${picked.length} promoted. ${_failures.length} errors.';_data=_repo.loadPlacement();});
        widget.onBusyChanged?.call(false);
        if(done>0)widget.onChanged?.call();
      }
    }
  }
  @override Widget build(BuildContext context)=>PopScope(canPop:!_busy,child:FutureBuilder(
    future:_data,builder:(context,snapshot){
      if(snapshot.hasError)return Center(child:Column(mainAxisSize:MainAxisSize.min,children:[
        Text(schoolErrorMessage(snapshot.error!)),TextButton(onPressed:_reload,child:const Text('Retry'))]));
      if(!snapshot.hasData)return const Center(child:CircularProgressIndicator());
      final (classes,students)=snapshot.data!;
      final eligible=students.where((s)=>s.classId==_from).toList();
      final shown=eligible.where((s)=>'${s.listName} ${s.admissionNo} ${s.rollNo}'.toLowerCase().contains(_search)).toList();
      final destinations=classes.where((c)=>c.active&&c.id!=_from).toList();
      final source=classes.any((c)=>c.id==_from)?_from:null;
      final dest=destinations.any((c)=>c.id==_to)?_to:null;
      return Column(children:[
        Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          LayoutBuilder(builder:(context,c){
            final fields=[
              DropdownButtonFormField<String>(key:ValueKey('promotion_from_$source'),initialValue:source,isExpanded:true,
                decoration:const InputDecoration(labelText:'Current class'),items:[for(final k in classes)DropdownMenuItem(value:k.id,child:Text(k.label,overflow:TextOverflow.ellipsis))],
                onChanged:_busy?null:(v)=>setState((){_from=v;_to=null;_selected.clear();})),
              DropdownButtonFormField<String>(key:ValueKey('promotion_to_${source}_$dest'),initialValue:dest,isExpanded:true,
                decoration:const InputDecoration(labelText:'Promote to'),items:[for(final k in destinations)DropdownMenuItem(value:k.id,child:Text(k.label,overflow:TextOverflow.ellipsis))],
                onChanged:_busy?null:(v)=>setState(()=>_to=v)),
              if(_sessionsReady&&_sessions.isEmpty)
                TextField(controller:_year,enabled:!_busy,decoration:const InputDecoration(labelText:'New academic year',hintText:'2027–2028'),onChanged:(_)=>setState((){}))
              else DropdownButtonFormField<String>(
                key:ValueKey('session-${_year.text}'),initialValue:_validSession?_year.text:null,isExpanded:true,
                decoration:const InputDecoration(labelText:'Active academic session'),
                items:[for(final session in _sessions.where((r)=>r.data()['status']=='active'&&StudentPromotionRepository.validYear(syllabusYearKey(r.data()['title']))))
                  DropdownMenuItem(value:syllabusYearKey(session.data()['title']),child:Text(syllabusText(session.data()['title']),overflow:TextOverflow.ellipsis))],
                onChanged:_busy||!_sessionsReady?null:(v)=>setState(()=>_year.text=v??'')),
              DropdownButtonFormField<String>(initialValue:_term,isExpanded:true,decoration:const InputDecoration(labelText:'Term'),
                items:[for(final s in const ['Annual','Term 1','Term 2','Term 3'])DropdownMenuItem(value:s,child:Text(s))],
                onChanged:_busy?null:(v)=>setState(()=>_term=v??'Annual')),
            ];
            final cols=c.maxWidth>=740?4:2;
            return Wrap(spacing:8,runSpacing:8,children:[for(final field in fields)SizedBox(width:(c.maxWidth-(cols-1)*8)/cols,child:field)]);
          }),
          if(!_sessionsReady)TextButton(onPressed:_busy?null:_loadSessions,child:Text(_sessionError==null?'Loading academic sessions…':'Retry loading academic sessions')),
          if(_sessionsReady&&_sessions.isNotEmpty&&!_validSession)const Text('Activate a valid academic year in Syllabus & Planning before promoting.'),
          const SizedBox(height:8),
          TextField(enabled:!_busy,decoration:const InputDecoration(prefixIcon:Icon(Icons.search),hintText:'Search students in current class',isDense:true),onChanged:(v)=>setState(()=>_search=v.toLowerCase().trim())),
          Row(children:[
            Checkbox(value:shown.isNotEmpty&&shown.every((s)=>_selected.contains(s.id)),onChanged:_busy||shown.isEmpty?null:(v)=>setState((){
              for(final s in shown){if(v==true){_selected.add(s.id);}else{_selected.remove(s.id);}}
            })),
            const Expanded(child:Text('Select all shown')),
            Text('${_selected.length} selected'),
          ]),
          if(_busy)const LinearProgressIndicator(),
          if(_progress.isNotEmpty)Text(_progress,maxLines:2),
          if(_failures.isNotEmpty)TextButton(onPressed:()=>showDialog<void>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Promotion errors'),
            content:SizedBox(width:500,child:SingleChildScrollView(child:Text(_failures.join('\n\n')))),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Close'))])),child:const Text('View errors')),
        ])),
        const Divider(height:1),
        Expanded(child:shown.isEmpty?Center(child:Text(source==null?'Select a current class.':'No eligible students match.')):ListView.builder(
          itemCount:shown.length,itemBuilder:(context,i){
            final s=shown[i];return CheckboxListTile(value:_selected.contains(s.id),title:Text(s.listName,maxLines:2,overflow:TextOverflow.ellipsis),
              subtitle:Text(s.admissionNo+' · '+(classes.where((c)=>c.id==s.classId).firstOrNull?.label??studentClassLabel(s.classId))),secondary:IconButton(tooltip:'Enrollment history',onPressed:_busy?null:()=>Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>StudentEnrollmentHistoryPage(studentId:s.id,name:s.fullName))),icon:StudentAvatar(studentId:s.id,name:s.fullName,photoPath:s.photoPath)),
              onChanged:_busy?null:(v)=>setState((){if(v==true){_selected.add(s.id);}else{_selected.remove(s.id);}}));
          })),
        Padding(padding:const EdgeInsets.all(12),child:SizedBox(width:double.infinity,child:FilledButton.icon(
          onPressed:_busy||source==null||dest==null||_selected.isEmpty||!_validSession?null:()=>_promote(classes,students),
          icon:const Icon(Icons.upgrade),label:Text(_busy?'Promoting…':'Review promotion (${_selected.length})')))),
      ]);
    }));
}
