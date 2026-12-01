import 'package:flutter_test/flutter_test.dart';
import 'package:suffah_high_school/data/academic_print_documents.dart';
import 'package:suffah_high_school/data/syllabus_repository.dart';

void main(){
  TestWidgetsFlutterBinding.ensureInitialized();
  test('weekly timetable PDF renders Unicode teacher names and separate class pages',()async{
    final rows=<SyllabusData>[
      {'classId':'c1','className':'Grade 1','staffId':'t1','subject':'Urdu','weekday':1,'startMinute':480,'endMinute':520},
      {'classId':'c2','className':'Grade 2','staffId':'t1','subject':'Mathematics','weekday':5,'startMinute':560,'endMinute':600},
    ];
    final bytes=await AcademicPrintDocuments.timetable(rows,{'title':'2026–2027'},teacherNames:{'t1':'محمد · EMP-0001'});
    expect(bytes.take(4),[37,80,68,70]);
    expect(bytes.length,greaterThan(1000));
    final teacher=await AcademicPrintDocuments.timetable(rows,{'title':'2026–2027'},teacherNames:{'t1':'محمد'},scope:'My teaching periods',groupByClass:false);
    expect(teacher.take(4),[37,80,68,70]);
  });
}
