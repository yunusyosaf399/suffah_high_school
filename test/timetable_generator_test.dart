import 'package:flutter_test/flutter_test.dart';
import 'package:suffah_high_school/data/timetable_generator.dart';
import 'package:suffah_high_school/data/academic_timetable_repository.dart';
import 'package:suffah_high_school/data/staff_repository.dart';

const a=TeacherAssignment(id:'a',staffId:'private-employee-id',classId:'private-class-a',className:'Class A',subject:'Math',subjectId:'math',active:true);
const b=TeacherAssignment(id:'b',staffId:'private-employee-id',classId:'private-class-b',className:'Class B',subject:'Math',subjectId:'math',active:true);
TimetableDemand demand(TeacherAssignment a,int n)=>TimetableDemand(classId:a.classId,className:a.className,subjectId:a.subjectId,subject:a.subject,weeklyPeriods:n,assignments:[a]);
void main(){
  test('slots respect break and working days',(){
    final s=timetableSlots(days:{1},start:480,end:660,duration:40,breakStart:560,breakDuration:20);
    expect(s.map((s)=>s.start),[480,520,580,620]);
  });
  test('Friday ends earlier, excludes late breaks and honors other days',(){
    final slots=timetableSlots(days:{4,5,6},start:480,end:840,duration:40,breakStart:660,breakDuration:20,fridayEnd:720);
    expect(slots.where((s)=>s.day==5).every((s)=>s.end<=720),isTrue);
    expect(slots.where((s)=>s.day==5).length,lessThan(slots.where((s)=>s.day==4).length));
    expect(slots.where((s)=>s.day==4).length,slots.where((s)=>s.day==6).length);
    final early=timetableSlots(days:{5},start:480,end:840,duration:40,breakStart:660,breakDuration:20,fridayEnd:600);
    expect(early.map((s)=>s.start),[480,520,560]);
    expect(()=>timetableSlots(days:{5},start:480,end:840,duration:40,fridayEnd:900),throwsFormatException);
  });
  test('local schedule meets targets without teacher overlaps and retains existing periods',(){
    final slots=timetableSlots(days:{1,2},start:480,end:600,duration:40);
    final existing=[timetableEntry(a,slots.first)];
    final p=TimetableProblem(demands:[demand(a,3),demand(b,3)],slots:slots,existing:existing);
    final result=p.generate();
    expect(result.entries.length,5);
    expect(result.remaining,0);
    for(final row in result.entries){expect(timetableConflict(row,existing.single),false);}
    for(var i=0;i<result.entries.length;i++)for(var j=0;j<i;j++)expect(timetableConflict(result.entries[i],result.entries[j]),false);
  });
  test('impossible demand produces a visible partial result',(){
    final p=TimetableProblem(demands:[demand(a,3),demand(b,3)],slots:const [TimetableSlot(1,480,520)],existing:[]);
    expect(p.generate().entries.length,1);
    expect(p.generate().remaining,5);
  });
  test('AI draft validates assignment ids, conflicts and target counts',(){
    final p=TimetableProblem(demands:[demand(a,1),demand(b,1)],slots:const [TimetableSlot(1,480,520),TimetableSlot(1,520,560)],existing:[]);
    expect(p.parseAi('{"periods":[{"assignment":0,"slot":0},{"assignment":1,"slot":1}]}').remaining,0);
    expect(()=>p.parseAi('{"periods":[{"assignment":0,"slot":0},{"assignment":1,"slot":0}]}'),throwsFormatException);
    expect(()=>p.parseAi('{"periods":[{"assignment":9,"slot":0}]}'),throwsFormatException);
    expect(()=>p.parseAi('{"periods":[{"assignment":0,"slot":0},{"assignment":0,"slot":1}]}'),throwsFormatException);
    expect(p.aiPrompt(),isNot(contains('private-')));
    expect(p.aiPrompt(),isNot(contains('Class A')));
  });
}
