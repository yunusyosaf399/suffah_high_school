import 'package:flutter_test/flutter_test.dart';
import 'package:suffah_high_school/data/student_admin_documents.dart';
import 'package:suffah_high_school/data/student_documents_repository.dart';

void main(){
 TestWidgetsFlutterBinding.ensureInitialized();
 const student=StudentDocumentFolder(id:'s1',name:'Example Student',registrationNo:'ST-1',rollNo:'10',classLabel:'Grade 1 A',guardianName:'Guardian');
 test('blank templates do not copy private values and require no student',(){
   for(final k in StudentAdminKind.values.where((k)=>k.blankAllowed)){
     final r=makeStudentAdminDocument(k,blank:true,student:student,record:{'guardianPhone':'private'});
     expect(r.sections.expand((s)=>s.fields).every((f)=>f.value.isEmpty),isTrue);
   }
   expect(()=>makeStudentAdminDocument(StudentAdminKind.profile,blank:true),throwsArgumentError);
 });
 test('register excludes drafts and archived students; clearance is not certified',(){
   const archived=StudentDocumentFolder(id:'s2',name:'Archived',registrationNo:'2',active:false,classLabel:'Grade 1 A');
   final r=makeStudentAdminDocument(StudentAdminKind.register,blank:false,classLabel:'Grade 1 A',roster:[student,archived]);
   expect(r.rows.length,1);expect(r.rows.single[3],student.name);
   final c=makeStudentAdminDocument(StudentAdminKind.clearance,blank:false,student:student);
   expect(c.sections.last.fields.every((f)=>f.value.isEmpty),isTrue);
   expect(c.note,contains('not proof of no dues'));
 });
 test('history does not infer previous placements and profile omits private medical fields',(){
   final h=makeStudentAdminDocument(StudentAdminKind.history,blank:false,student:student);
   expect(h.rows,isEmpty);expect(h.note,contains('not inferred'));
   final p=makeStudentAdminDocument(StudentAdminKind.profile,blank:false,student:student,record:{'details':{'health':{'medicalConditions':'Sensitive'}}});
   expect(p.sections.expand((s)=>s.fields).map((f)=>f.value),isNot(contains('Sensitive')));
 });
 test('all nine documents generate valid PDFs',()async{
   for(final k in StudentAdminKind.values){
     final r=makeStudentAdminDocument(k,blank:k.blankAllowed,student:student,roster:[student],classLabel:student.classLabel);
     final bytes=await StudentAdminPdf.build(r);
     expect(bytes.take(4),[37,80,68,70],reason:k.name);
   }
 });
}
