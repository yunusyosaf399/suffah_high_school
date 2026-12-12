import 'package:flutter/material.dart';
import '../data/syllabus_repository.dart';
import '../data/staff_repository.dart';
import '../data/school_errors.dart';
import '../data/teacher_leave_repository.dart';

class TeacherLeavePage extends StatefulWidget {
  const TeacherLeavePage({super.key,this.staffId='',this.reviewer=false,this.initialDate});
  final String staffId;final bool reviewer;final DateTime? initialDate;
  @override State<TeacherLeavePage> createState()=>_TeacherLeavePageState();
}
class _TeacherLeavePageState extends State<TeacherLeavePage>{
  final _repo=SyllabusRepository();
  late final _leave=TeacherLeaveRepository(_repo);
  late DateTime _date=widget.initialDate??TeacherLeaveRepository.schoolToday();
  List<SyllabusRecord> _rows=[];
  Map<String,String> _names={};
  bool _busy=false,_ready=false;
  String? _error;
  String get _key=>TeacherLeaveRepository.dateKey(_date);
  @override void initState(){super.initState();_run(_load);}
  Future<void> _run(Future<void> Function() task)async{
    if(_busy)return;
    setState((){_busy=true;_error=null;});
    try{await task();}catch(e){if(mounted)setState(()=>_error=schoolErrorMessage(e));}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  Future<void> _load()async{
    setState(()=>_ready=false);
    final date=_key;
    List<SyllabusRecord> rows;
    Map<String,String> names={};
    if(widget.reviewer){
      rows=await _leave.all(date);
      final staff=await _repo.list(_repo.db.collection('staff'));
      names={for(final d in staff)d.id:StaffMember.fromSnapshot(d).fullName};
    }else{
      final row=await _leave.own(date,widget.staffId);
      rows=row.exists?[row]:[];
    }
    if(mounted)setState((){
      _rows=rows..sort((a,b)=>syllabusText(b.data()?['status']).compareTo(syllabusText(a.data()?['status'])));
      _names=names;_ready=true;
    });
  }
  Future<void> _chooseDate()async{
    final date=await showDatePicker(context:context,initialDate:_date,firstDate:DateTime(2000),lastDate:DateTime(2200));
    if(date!=null&&mounted){setState(()=>_date=date);await _run(_load);}
  }
  Future<String?> _note(String title,String label,int max)async{
    final c=TextEditingController();
    final value=await showDialog<String>(context:context,builder:(ctx)=>AlertDialog(
      title:Text(title),content:TextField(controller:c,maxLength:max,maxLines:4,decoration:InputDecoration(labelText:label)),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cancel')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,c.text.trim()),child:const Text('Confirm'))]));
    c.dispose();return value;
  }
  Future<void> _submit()async{
    final reason=await _note('Request leave for $_key','Private reason',1000);
    if(reason==null||!mounted)return;
    await _run(()async{await _leave.submit(_key,widget.staffId,reason);await _load();});
  }
  Future<void> _decide(SyllabusRecord row,bool approve)async{
    final note=await _note(approve?'Approve teacher leave?':'Reject teacher leave?','Optional review note',500);
    if(note==null||!mounted)return;
    await _run(()async{await _leave.decide(_key,row.id,approve,note);await _load();});
  }
  @override Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:Text(widget.reviewer?'Teacher leave requests':'My leave requests'),actions:[
      IconButton(tooltip:'Refresh',onPressed:_busy?null:()=>_run(_load),icon:const Icon(Icons.refresh)),
    ]),
    body:ListView(padding:const EdgeInsets.all(14),children:[
      OutlinedButton.icon(onPressed:_busy?null:_chooseDate,icon:const Icon(Icons.calendar_today),label:Text(_key)),
      Text(widget.reviewer?'Review requests for the selected school day. Approved leave is picked up by substitutions; review any existing cover assignments after approval.':'Request leave for a school day. Only you and the owner can read your reason. One request per date; the owner makes the final decision.'),
      if(_busy)const LinearProgressIndicator(),
      if(_error!=null)Text(_error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
      if(_ready)...[
        if(_rows.isEmpty)const Padding(padding:EdgeInsets.symmetric(vertical:12),child:Text('No leave requests for this date.')),
        if(!widget.reviewer&&_rows.isEmpty&&_key.compareTo(TeacherLeaveRepository.dateKey(TeacherLeaveRepository.schoolToday()))>=0)
          FilledButton.icon(onPressed:_busy?null:_submit,icon:const Icon(Icons.add),label:const Text('Request leave')),
        for(final row in _rows)Card(child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          if(widget.reviewer)Text(_names[row.id]??row.id,style:Theme.of(context).textTheme.titleMedium),
          Text(switch(row.data()?['status']){'approved'=>'Approved','rejected'=>'Rejected',_=>'Pending'},style:Theme.of(context).textTheme.titleMedium),
          const SizedBox(height:8),Text(syllabusText(row.data()?['reason'])),
          if(syllabusText(row.data()?['reviewNote']).isNotEmpty)Text('Review: '+syllabusText(row.data()?['reviewNote'])),
          if(widget.reviewer&&row.data()?['status']=='pending')Wrap(spacing:8,children:[
            FilledButton(onPressed:_busy?null:()=>_decide(row,true),child:const Text('Approve')),
            OutlinedButton(onPressed:_busy?null:()=>_decide(row,false),child:const Text('Reject')),
          ]),
        ]))),
      ],
    ]),
  );
}
