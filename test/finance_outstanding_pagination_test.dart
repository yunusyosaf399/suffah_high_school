import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suffah_high_school/data/finance_models.dart';
import 'package:suffah_high_school/data/finance_repository.dart';
import 'package:suffah_high_school/data/history_cursor.dart';
import 'package:suffah_high_school/data/school_repository.dart';
import 'package:suffah_high_school/screens/finance_fees_tab.dart';

// Test-only opaque cursor; no Firestore snapshot methods are invoked.
// ignore: subtype_of_sealed_class
class _Cursor implements QueryDocumentSnapshot<Map<String,dynamic>> {
  @override
  dynamic noSuchMethod(Invocation invocation)=>super.noSuchMethod(invocation);
}
class _Repository extends FinanceRepository {
  int pages=0,counts=0,legacyStreams=0;
  bool failNext=false;
  static const old=FinanceBill(id:'old-fee',amountMinor:10000,paidMinor:2500,
    month:'2022-01',category:'tuition',title:'Tuition',studentId:'old',studentName:'Old student');
  static const newer=FinanceBill(id:'new-fee',amountMinor:10000,paidMinor:0,
    month:'2026-12',category:'tuition',title:'Tuition',studentId:'new',studentName:'New student');
  @override Future<List<StudentRecord>> loadStudents()async=>[];
  @override Future<int?> countOutstandingFees()async{counts++;return 2;}
  @override Stream<List<FinanceBill>> watchFeeBills(){legacyStreams++;return Stream.value([]);}
  @override Stream<List<FinanceBill>> watchFeeBillsForHistory({dynamic paidPeriod}){
    legacyStreams++;return Stream.value([]);
  }
  @override FinanceOutstandingPager outstandingFeePager(){
    final cursor=_Cursor();
    return FinanceOutstandingPager(checkAccount:(){},fetch:(after)async{
      pages++;
      if(failNext){failNext=false;throw StateError('Test query failed');}
      return after==null
        ?HistoryPage(rows:{old.id:old},cursor:cursor,hasMore:true)
        :HistoryPage(rows:{newer.id:newer},cursor:cursor,hasMore:false);
    });
  }
}
void main(){
  testWidgets('outstanding collections load one page, retry and refresh without legacy stream',(tester)async{
    tester.view.physicalSize=const Size(430,950);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repo=_Repository();
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:FinanceCollectionsTab(
      repository:repo,serverHistory:true))));
    await tester.pumpAndSettle();
    expect(repo.pages,1);expect(repo.counts,1);expect(repo.legacyStreams,0);
    expect(find.textContaining('Outstanding: 1 loaded / 2'),findsOneWidget);
    expect(find.byKey(const Key('finance_bill_old-fee')),findsOneWidget);
    expect(find.byKey(const Key('finance_bill_new-fee')),findsNothing);
    repo.failNext=true;
    await tester.tap(find.byKey(const Key('finance_more_outstanding')));
    await tester.pumpAndSettle();
    expect(find.text('Retry outstanding fees'),findsOneWidget);
    expect(find.byKey(const Key('finance_bill_old-fee')),findsOneWidget);
    await tester.tap(find.byKey(const Key('finance_more_outstanding')));
    await tester.pumpAndSettle();
    expect(repo.pages,3);
    expect(find.textContaining('Outstanding: 2 loaded / 2'),findsOneWidget);
    expect(find.byKey(const Key('finance_bill_new-fee')),findsOneWidget);
    expect(find.byKey(const Key('finance_more_outstanding')),findsNothing);
    await tester.tap(find.byKey(const Key('finance_refresh_outstanding')));
    await tester.pumpAndSettle();
    expect(repo.pages,4);expect(repo.counts,2);expect(repo.legacyStreams,0);
    expect(find.byKey(const Key('finance_bill_new-fee')),findsNothing);
    expect(tester.takeException(),isNull);
  });
}
