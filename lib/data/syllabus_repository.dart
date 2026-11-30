import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'school_repository.dart';
import 'class_subject_repository.dart';
import 'staff_repository.dart';

typedef SyllabusData = Map<String,dynamic>;
typedef SyllabusRecord = DocumentSnapshot<SyllabusData>;
List<SyllabusData> syllabusRows(dynamic value) => value is List
    ? value.whereType<Map>().map((m)=>Map<String,dynamic>.from(m)).toList() : [];
String syllabusText(dynamic value)=>value?.toString()??'';
String syllabusDate(DateTime d)=>d.toIso8601String().substring(0,10);
String syllabusYearKey(dynamic value)=>syllabusText(value).trim().replaceAll('–','-').replaceAll(RegExp(r'\s+'),'');
List<SyllabusData> syllabusCopyTopics(dynamic source)=>syllabusRows(source).map((t)=>{...t,'due':'','term':''}).toList();
Set<String> syllabusDueTopicIds(List<SyllabusData> topics,String date)=>
    topics.where((t)=>syllabusText(t['due']).isNotEmpty&&syllabusText(t['due']).compareTo(date)<=0)
      .map((t)=>syllabusText(t['id'])).where((id)=>id.isNotEmpty).toSet();
String syllabusCoverageText(String year,List<SyllabusData> topics,Set<String> ids){
  final selected=topics.where((t)=>ids.contains(t['id'])).toList();
  if(selected.isEmpty)return '';
  return year+'\n'+selected.map((t)=>syllabusText(t['chapter'])+' — '+syllabusText(t['topic'])).join('\n');
}

double syllabusCompletion(List<SyllabusData> topics,Set<String> done){
  int total=0,complete=0;
  for(final t in topics){
    final p=t['periods'];final weight=p is int&&p>0?p:1;
    total+=weight;if(done.contains(t['id']))complete+=weight;
  }
  return total==0?0:complete/total;
}

class SyllabusRepository{
  SyllabusRepository({FirebaseFirestore? db,FirebaseAuth? auth}):
    db=db??FirebaseFirestore.instance,auth=auth??FirebaseAuth.instance;
  final FirebaseFirestore db;final FirebaseAuth auth;
  static const server=GetOptions(source:Source.server);
  String get uid=>auth.currentUser?.uid??(throw StateError('Sign in again.'));
  Future<List<QueryDocumentSnapshot<SyllabusData>>> list(Query<SyllabusData> q)async=>
    (await q.get(server).timeout(const Duration(seconds:20))).docs;
  Future<SyllabusRecord> get(DocumentReference<SyllabusData> ref)=>
    ref.get(server).timeout(const Duration(seconds:20));
  CollectionReference<SyllabusData> get years=>db.collection('academic_years');
  CollectionReference<SyllabusData> plans(String c,String y)=>
    db.collection('syllabus_classes').doc(c).collection('years').doc(y).collection('plans');
  Future<List<SchoolClass>> classes()async=>(await list(db.collection('classes'))).map(SchoolClass.fromSnapshot).toList();
  Future<List<ClassSubject>> subjects(String c)async=>
    (await list(db.collection('classes').doc(c).collection('subjects'))).map(ClassSubject.fromSnapshot).toList();
  Future<List<TeacherAssignment>> assignments(String staffId)async=>
    (await list(db.collection('teacher_assignments').where('staffId',isEqualTo:staffId)))
      .map(TeacherAssignment.fromSnapshot).where((a)=>a.active&&a.subjectId.isNotEmpty).toList();
  Future<(String,String)> parentPlacement(String studentId)async{
    final d=(await get(db.collection('parent_children').doc(studentId))).data();
    final c=syllabusText(d?['classId']);
    if(c.isEmpty)throw StateError('Ask the owner to sync your child records.');
    await db.collection('syllabus_parent_grants').doc(uid).collection('classes').doc(c)
      .set({'studentId':studentId}).timeout(const Duration(seconds:20));
    return (c,syllabusYearKey(d?['academicYear']));
  }
  Future<void> save(DocumentReference<SyllabusData> ref,SyllabusData data)=>
    ref.set({...data,'updatedAt':FieldValue.serverTimestamp()}).timeout(const Duration(seconds:20));
  Future<void> addAssessment(DocumentReference<SyllabusData> ref,SyllabusData data)async{
    await ref.collection('assessments').add({...data,'createdAt':FieldValue.serverTimestamp()}).timeout(const Duration(seconds:20));
  }

  Future<(String,List<SyllabusData>)> assessmentTopics(TeacherAssignment assignment,DateTime onDate)async{
    final date=syllabusDate(onDate);
    final matches=(await list(years)).where((y){
      final d=y.data();
      return syllabusText(d['start']).compareTo(date)<=0&&syllabusText(d['end']).compareTo(date)>=0;
    }).toList();
    if(matches.length!=1)throw StateError(matches.isEmpty?'No academic year contains this date.':'Overlapping academic years. Resolve the dates first.');
    final year=matches.single;
    final id=assignment.subjectId.isEmpty?classSubjectId(assignment.subject):assignment.subjectId;
    final d=(await get(plans(assignment.classId,year.id).doc(id))).data();
    if(d==null||d['published']!=true)throw StateError('No published syllabus exists for this subject and year.');
    return (syllabusText(year.data()['title']),syllabusRows(d['topics']));
  }

  Future<List<SyllabusRecord>> yearPlans(String yearId) async {
    final result=<SyllabusRecord>[];
    final all=await classes();
    // Bounded parallelism; no collection-group index or global listener.
    for(var i=0;i<all.length;i+=6){
      final lists=await Future.wait(all.skip(i).take(6).map((c)=>list(plans(c.id,yearId))));
      for(final rows in lists)result.addAll(rows);
    }
    return result;
  }

  Future<(int,int,List<String>)> copyYear(String source,String target,{Set<String>? classIds})async{
    if(source==target)throw ArgumentError('Choose a different source year.');
    final y=(await get(years.doc(target))).data();
    if(y==null||y['status']=='archived')throw StateError('Choose an open destination year.');
    final sourcePlans=await yearPlans(source);
    var copied=0,skipped=0;
    final errors=<String>[];
    for(final record in sourcePlans){
      final data=record.data()!;
      final c=syllabusText(data['classId']);
      if(classIds!=null&&!classIds.contains(c))continue;
      final ref=plans(c,target).doc(record.id);
      try{
        final created=await db.runTransaction<bool>((tx)async{
          final old=await tx.get(ref);
          if(old.exists)return false;
          final klass=await tx.get(db.collection('classes').doc(c));
          final subject=await tx.get(db.collection('classes').doc(c).collection('subjects').doc(record.id));
          if(klass.data()?['active']!=true||subject.data()?['active']!=true)return false;
          final topics=syllabusCopyTopics(data['topics']);
          tx.set(ref,{'classId':c,'yearId':target,'subjectId':record.id,
            'subject':subject.data()!['name'],'className':data['className'],
            'book':data['book']??'','topics':topics,'published':false,'updatedAt':FieldValue.serverTimestamp()});
          return true;
        }).timeout(const Duration(seconds:30));
        if(created){copied++;}else{skipped++;}
      }catch(e){errors.add(syllabusText(data['className'])+' / '+syllabusText(data['subject'])+': '+e.toString());}
    }
    return (copied,skipped,errors);
  }

  Future<void> logLesson(DocumentReference<SyllabusData> plan,SyllabusData data)async{
    await plan.collection('lessons').add({...data,'createdBy':uid,'createdAt':FieldValue.serverTimestamp()})
      .timeout(const Duration(seconds:20));
  }

  Future<void> proposeRevision(DocumentReference<SyllabusData> plan,SyllabusData current,
      List<SyllabusData> proposed,String reason)async{
    await plan.collection('revisions').add({
      'before':syllabusRows(current['topics']),'after':proposed,'reason':reason,
      'status':'pending','proposedBy':uid,'createdAt':FieldValue.serverTimestamp(),
    }).timeout(const Duration(seconds:20));
  }

  Future<void> decideRevision(DocumentReference<SyllabusData> plan,String revisionId,bool approve)async{
    final ref=plan.collection('revisions').doc(revisionId);
    await db.runTransaction((tx)async{
      final proposal=(await tx.get(ref)).data();
      final current=(await tx.get(plan)).data();
      if(proposal==null||proposal['status']!='pending'||current==null||current['published']!=true){
        throw StateError('The proposal is no longer pending.');
      }
      // Firestore rules compare the full original topic list as well, so
      // concurrent revisions cannot overwrite each other.
      if(approve){
        tx.update(plan,{'topics':proposal['after'],'lastRevisionId':revisionId,'updatedAt':FieldValue.serverTimestamp()});
      }
      tx.update(ref,{'status':approve?'approved':'rejected','decidedBy':uid,'decidedAt':FieldValue.serverTimestamp()});
    }).timeout(const Duration(seconds:30));
  }

  Future<List<SyllabusData>> analytics(String yearId)async{
    final records=await yearPlans(yearId);
    final result=<SyllabusData>[];
    for(var i=0;i<records.length;i+=8){
      final rows=await Future.wait(records.skip(i).take(8).map((record)async{
        final d=record.data()!;
        final topics=syllabusRows(d['topics']);
        final published=d['published']==true;
        final progress=published?(await get(record.reference.collection('progress').doc('current'))).data():null;
        final done=(progress?['completed'] as List? ?? []).whereType<String>().toSet();
        final today=syllabusDate(DateTime.now());
        var total=0,completed=0,planned=0,overdue=0;
        if(published)for(final t in topics){
          final p=t['periods'];final weight=p is int&&p>0?p:1;
          final due=syllabusText(t['due']);
          total+=weight;
          if(done.contains(t['id']))completed+=weight;
          if(due.isNotEmpty&&due.compareTo(today)<=0){
            planned+=weight;if(!done.contains(t['id']))overdue+=weight;
          }
        }
        return <String,dynamic>{'class':d['className'],'subject':d['subject'],'published':published,
          'total':total,'completed':completed,'planned':planned,'overdue':overdue};
      }));
      result.addAll(rows);
    }
    return result;
  }

}
