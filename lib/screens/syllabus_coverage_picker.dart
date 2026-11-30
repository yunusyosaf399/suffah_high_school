import 'package:flutter/material.dart';
import '../data/syllabus_repository.dart';
import '../data/staff_repository.dart';
import '../data/class_subject_repository.dart';
import '../data/school_errors.dart';

Future<String?> pickSyllabusCoverage(BuildContext context,TeacherAssignment assignment,DateTime date) =>
  showDialog<String>(context:context,builder:(_)=>_CoverageDialog(assignment:assignment,date:date));

class _CoverageDialog extends StatefulWidget{
  const _CoverageDialog({required this.assignment,required this.date});
  final TeacherAssignment assignment;final DateTime date;
  @override State<_CoverageDialog> createState()=>_CoverageDialogState();
}
class _CoverageDialogState extends State<_CoverageDialog>{
  final repo=SyllabusRepository();
  late final future=_load();
  List<SyllabusData> topics=[];final selected=<String>{};
  String yearTitle='';
  Future<void> _load()async{
    final date=syllabusDate(widget.date);
    final years=(await repo.list(repo.years)).where((y){
      final d=y.data();return syllabusText(d['start']).compareTo(date)<=0&&syllabusText(d['end']).compareTo(date)>=0;
    }).toList();
    if(years.length!=1)throw StateError(years.isEmpty?'No academic year contains this date.':'More than one academic year contains this date. Resolve overlapping years first.');
    final year=years.single;yearTitle=syllabusText(year.data()['title']);
    final a=widget.assignment;
    final id=a.subjectId.isEmpty?classSubjectId(a.subject):a.subjectId;
    final d=(await repo.get(repo.plans(a.classId,year.id).doc(id))).data();
    if(d==null||d['published']!=true)throw StateError('No published syllabus exists for this subject and year.');
    topics=syllabusRows(d['topics']);
    selected.addAll(topics.where((t)=>syllabusText(t['due']).isNotEmpty&&syllabusText(t['due']).compareTo(date)<=0).map((t)=>syllabusText(t['id'])));
  }
  String get coverage=>yearTitle+'\n'+topics.where((t)=>selected.contains(t['id'])).map((t)=>syllabusText(t['chapter'])+' — '+syllabusText(t['topic'])).join('\n');
  @override Widget build(BuildContext context)=>FutureBuilder<void>(future:future,builder:(context,snapshot){
    final ready=snapshot.connectionState==ConnectionState.done&&!snapshot.hasError;
    return AlertDialog(scrollable:true,title:Text(widget.assignment.subject+' syllabus'),
      content:SizedBox(width:480,child:Column(mainAxisSize:MainAxisSize.min,children:[
        if(snapshot.hasError)Text(schoolErrorMessage(snapshot.error!))
        else if(!ready)const LinearProgressIndicator()
        else...[
          Text(yearTitle+' · Topics planned through '+syllabusDate(widget.date)+' are preselected. Adjust as needed.'),
          TextButton(onPressed:()=>setState((){if(selected.length==topics.length){selected.clear();}else{selected.addAll(topics.map((t)=>syllabusText(t['id'])));}}),child:const Text('Select / clear all')),
          for(final t in topics)CheckboxListTile(value:selected.contains(t['id']),title:Text(syllabusText(t['chapter'])+' — '+syllabusText(t['topic'])),onChanged:(v)=>setState((){if(v==true){selected.add(syllabusText(t['id']));}else{selected.remove(t['id']);}})),
          if(coverage.length>20000)const Text('Select fewer topics (20,000 character limit).'),
        ],
      ])),actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Cancel')),
        TextButton(onPressed:()=>Navigator.pop(context,''),child:const Text('Clear coverage')),
        FilledButton(onPressed:ready&&selected.isNotEmpty&&coverage.length<=20000?()=>Navigator.pop(context,coverage):null,child:const Text('Use selected topics'))]);
  });
}
