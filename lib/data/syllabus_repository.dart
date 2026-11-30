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
  Future<String> parentClass(String studentId)async{
    final d=(await get(db.collection('parent_children').doc(studentId))).data();
    final c=syllabusText(d?['classId']);
    if(c.isEmpty)throw StateError('Ask the owner to sync your child records.');
    await db.collection('syllabus_parent_grants').doc(uid).collection('classes').doc(c)
      .set({'studentId':studentId}).timeout(const Duration(seconds:20));
    return c;
  }
  Future<void> save(DocumentReference<SyllabusData> ref,SyllabusData data)=>
    ref.set({...data,'updatedAt':FieldValue.serverTimestamp()}).timeout(const Duration(seconds:20));
  Future<void> addAssessment(DocumentReference<SyllabusData> ref,SyllabusData data)async{
    await ref.collection('assessments').add({...data,'createdAt':FieldValue.serverTimestamp()}).timeout(const Duration(seconds:20));
  }
}
