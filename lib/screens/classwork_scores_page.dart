import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../data/school_repository.dart';
import '../data/school_errors.dart';
import '../data/grade_policy.dart';
import 'student_avatar.dart';
import 'school_data_admin_page.dart';

class ClassworkScoresPage extends StatefulWidget{
  const ClassworkScoresPage({super.key,required this.workId,required this.work,required this.role});
  final String workId,role;final Map<String,dynamic> work;
  @override State<ClassworkScoresPage> createState()=>_ClassworkScoresPageState();
}
class _ClassworkScoresPageState extends State<ClassworkScoresPage>{
  final _db=FirebaseFirestore.instance;
  final _maximum=TextEditingController(text:'100');
  final _fields=<String,TextEditingController>{};
  final _saved=<String,Map<String,dynamic>>{};
  List<StudentRecord> _roster=[];
  bool _loading=true,_saving=false,_configured=false;
  String? _error;
  String get _classId=>gradeText(widget.work['classId']);
  CollectionReference<Map<String,dynamic>> get _scores=>_db.collection('classwork').doc(widget.workId).collection('grade_scores');
  @override void initState(){super.initState();_load();}
  Future<void> _load()async{
    try{
      const server=GetOptions(source:Source.server);
      final roster=await _db.collection('class_rosters').doc(_classId).collection('students').where('active',isEqualTo:true).limit(1001).get(server);
      final scores=await _scores.limit(1001).get(server);
      final config=await _db.collection('classwork').doc(widget.workId).collection('grade_settings').doc('current').get(server);
      if(roster.docs.length>1000||scores.docs.length>1000)throw StateError('Roster exceeds safe class limit.');
      if(!mounted)return;
      for(final c in _fields.values)c.dispose();_fields.clear();_saved.clear();
      for(final d in scores.docs)_saved[d.id]=d.data();
      _roster=roster.docs.map(StudentRecord.fromSnapshot).toList()..sort((a,b)=>a.fullName.compareTo(b.fullName));
      for(final s in _roster)_fields[s.id]=TextEditingController(text:gradeText(_saved[s.id]?['score']));
      _configured=config.exists;
      final max=config.data()?['maximum']??_saved.values.firstOrNull?['maximum'];
      if(max!=null)_maximum.text=gradeText(max);
      setState((){_loading=false;_error=null;});
    }catch(e){if(mounted)setState((){_loading=false;_error=schoolErrorMessage(e);});}
  }
  Future<void> _save()async{
    final max=double.tryParse(_maximum.text);
    if(max==null||!max.isFinite||max<=0||max>1000){setState(()=>_error='Enter a maximum between 0 and 1000.');return;}
    final pending=<String,double>{};
    for(final s in _roster){
      if(_saved.containsKey(s.id))continue;
      final raw=_fields[s.id]!.text.trim();if(raw.isEmpty)continue;
      final value=double.tryParse(raw);
      if(value==null||!GradeScore(value,max).valid){setState(()=>_error='Invalid marks for '+s.fullName);return;}
      pending[s.id]=value;
    }
    if(pending.isEmpty)return;
    setState((){_saving=true;_error=null;});
    try{
      final uid=FirebaseAuth.instance.currentUser!.uid;
      final config=_db.collection('classwork').doc(widget.workId).collection('grade_settings').doc('current');
      await _db.runTransaction((tx)async{final old=await tx.get(config);if(old.exists){if(old.data()?['maximum']!=max)throw StateError('Maximum marks changed. Refresh.');}else{tx.set(config,{'maximum':max,'recordedBy':uid,'recordedAt':FieldValue.serverTimestamp()});}});
      for(final e in pending.entries){
        final ref=_scores.doc(e.key);
        await _db.runTransaction((tx)async{
          final old=await tx.get(ref);
          if(old.exists)throw StateError('Marks were recorded elsewhere. Refresh.');
          tx.set(ref,{'studentId':e.key,'classId':_classId,'score':e.value,'maximum':max,'recordedBy':uid,'recordedAt':FieldValue.serverTimestamp()});
        });
      }
      await _load();
    }catch(e){if(mounted){await _load();if(mounted)setState(()=>_error=schoolErrorMessage(e));}}
    finally{if(mounted)setState(()=>_saving=false);}
  }
  @override void dispose(){_maximum.dispose();for(final c in _fields.values)c.dispose();super.dispose();}
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Activity marks'),actions:[IconButton(onPressed:_saving?null:(){setState(()=>_loading=true);_load();},icon:const Icon(Icons.refresh),tooltip:'Refresh')]),
    body:_loading?const Center(child:CircularProgressIndicator()):Column(children:[
      Expanded(child:ListView(padding:const EdgeInsets.all(14),children:[
        Text(gradeText(widget.work['title']),style:Theme.of(context).textTheme.titleLarge),
        Text(gradeText(widget.work['className'])+' · '+gradeText(widget.work['subject'])),
        const Text('Enter actual obtained marks. Blank is not assessed; enter 0 for an earned zero. Saved marks are locked for teachers; request a correction instead.'),
        TextField(controller:_maximum,enabled:!_saving&&!_configured&&_saved.isEmpty,keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:const InputDecoration(labelText:'Maximum marks for this activity')),
        if(_error!=null)Text(_error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
        for(final s in _roster)ListTile(dense:true,leading:StudentAvatar(studentId:s.id,name:s.fullName),title:Text(s.listName),subtitle:Text(s.id+' · '+s.rollNo),trailing:SizedBox(width:110,child:Row(children:[
          Expanded(child:TextField(controller:_fields[s.id],enabled:!_saving&&!_saved.containsKey(s.id),keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:const InputDecoration(isDense:true,labelText:'Marks'))),
          if(_saved.containsKey(s.id)&&widget.role=='teacher')IconButton(tooltip:'Request correction',onPressed:()=>requestSchoolCorrection(context,path:_scores.doc(s.id).path,data:_saved[s.id]!),icon:const Icon(Icons.edit_note)),
        ]))),
      ])),
      SafeArea(top:false,child:Padding(padding:const EdgeInsets.all(12),child:FilledButton.icon(onPressed:_saving||_roster.isEmpty?null:_save,icon:const Icon(Icons.save_outlined),label:Text(_saving?'Saving…':'Save new marks')))),
    ]));
}
