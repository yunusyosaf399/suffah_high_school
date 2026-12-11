import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suffah_high_school/data/school_report_batch.dart';
import 'package:suffah_high_school/screens/school_intelligence_dashboard.dart';

void main(){
  test('percentages preserve missing data and exclude unmarked attendance',(){
    expect(intelligenceRate(0,0),isNull);
    expect(intelligenceRate(101,100),isNull);
    expect(intelligenceRate(0,100),0);
    expect(intelligenceAttendance({'present':8,'late':1,'absent':1,'unmarked':20}),90);
    expect(intelligenceAttendance({'unmarked':4}),isNull);
  });
  testWidgets('dashboard displays real injected figures and month selection', (tester) async {
    final batch=SchoolReportBatch();
    addTearDown(batch.dispose);
    var opened=false;
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(child:
      SchoolIntelligenceDashboard(revision:0,batch:batch,
        onStudents:(){opened=true;},onAttendance:(){},onFinance:(){},onExams:(){},
        loader:()async=>const IntelligenceSnapshot(
          students:42,today:90,collection:80,outstanding:20000,submitted:1,
          currentMonth:'December 2026',
          months:[IntelligenceMonth('Nov',null,70,75),IntelligenceMonth('Dec',90,80,85)],
        ),
      ),
    ))));
    await tester.pumpAndSettle();
    expect(find.text('42'),findsOneWidget);
    expect(find.text('85.0%'),findsOneWidget);
    await tester.tap(find.text('Active students'));
    expect(opened,isTrue);
    await tester.ensureVisible(find.widgetWithText(ChoiceChip,'Nov'));
    await tester.tap(find.widgetWithText(ChoiceChip,'Nov'));
    await tester.pumpAndSettle();
    expect(find.text('75.0%'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
}
