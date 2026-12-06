import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suffah_high_school/data/finance_models.dart';
import 'package:suffah_high_school/data/analytics_period.dart';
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
  int pages=0,counts=0,legacyStreams=0,paidPages=0;
  bool longPage=false;
  final categoryCalls=<String>[];
  @override FinanceOutstandingPager categoryFeePager({required String category,String subcategory='all',required bool paid,AnalyticsPeriod? period}){
    categoryCalls.add('$category/$subcategory/$paid');
    final bill=FinanceBill(id:'one-time-test',amountMinor:10000,paidMinor:paid?10000:0,month:'2026-12',category:category,subcategory:subcategory=='all'?'Certificate Fee':subcategory,title:'Certificate Fee',studentName:'Category student');
    return FinanceOutstandingPager(checkAccount:(){},fetch:(_)async=>HistoryPage(rows:{bill.id:bill},cursor:null,hasMore:false));
  }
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
  @override FinancePaidHistoryPager paidHistoryPager({required bool salary,required AnalyticsPeriod period}){
    return FinancePaidHistoryPager(checkAccount:(){},fetch:(after)async{
      paidPages++;
      return const HistoryPage(rows:{'paid-fee':FinanceBill(id:'paid-fee',amountMinor:10000,paidMinor:10000,month:'2026-12',category:'tuition',title:'Tuition',studentId:'paid',studentName:'Paid student')},cursor:null,hasMore:false);
    });
  }
  @override FinanceOutstandingPager outstandingFeePager(){
    final cursor=_Cursor();
    return FinanceOutstandingPager(checkAccount:(){},fetch:(after)async{
      pages++;
      if(failNext){failNext=false;throw StateError('Test query failed');}
      return after==null
        ?HistoryPage(rows:{old.id:old,if(longPage)for(var i=0;i<15;i++)'bill-$i':FinanceBill(id:'bill-$i',studentName:'Student $i',amountMinor:5000,paidMinor:0,month:'2026-12',category:'tuition',title:'Tuition')},cursor:cursor,hasMore:true)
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
    expect(find.text('Retry fees'),findsOneWidget);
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
  testWidgets('compact controls separate paid records and auto paginate on scrolling',(tester)async{
    tester.view.physicalSize=const Size(390,760);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repo=_Repository()..longPage=true;
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:FinanceCollectionsTab(repository:repo,serverHistory:true))));
    await tester.pumpAndSettle();
    expect(repo.pages,1);
    expect(find.text('Quick Pay'),findsNothing);
    final filter=tester.getTopLeft(find.byKey(const Key('finance_collections_category')));
    final search=tester.getTopLeft(find.byKey(const Key('finance_collections_search')));
    expect((filter.dy-search.dy).abs(),lessThan(16));
    expect(find.text('Load more outstanding fees'),findsNothing);
    final list=find.byKey(const Key('finance_collections_list'));
    for(var i=0;i<12&&repo.pages==1;i++){
      await tester.drag(list,const Offset(0,-500));
      await tester.pumpAndSettle();
    }
    expect(repo.pages,2);
    expect(repo.paidPages,0);
    await tester.tap(find.text('Paid'));
    await tester.pumpAndSettle();
    expect(repo.paidPages,1);
    expect(find.byKey(const Key('finance_bill_paid-fee')),findsOneWidget);
    expect(find.byKey(const Key('finance_bill_old-fee')),findsNothing);
    expect(find.text('Collect'),findsNothing);
    expect(find.byKey(const Key('finance_paid_history_period')),findsOneWidget);
    await tester.tap(find.text('Outstanding'));
    await tester.pumpAndSettle();
    expect(repo.pages,2);
    expect(find.byKey(const Key('finance_bill_old-fee')),findsOneWidget);
    expect(find.byKey(const Key('finance_bill_paid-fee')),findsNothing);
    expect(tester.takeException(),isNull);
  });

  testWidgets('one-time category fetches its own server page and subtype independently',(tester)async{
    tester.view.physicalSize=const Size(390,760);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repo=_Repository();
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:FinanceCollectionsTab(repository:repo,serverHistory:true))));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('finance_bill_old-fee')),findsOneWidget);
    await tester.tap(find.byKey(const Key('finance_collections_category')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('One-time').last);
    await tester.pumpAndSettle();
    expect(repo.categoryCalls,['one_time/all/false']);
    expect(find.byKey(const Key('finance_bill_one-time-test')),findsOneWidget);
    expect(find.byKey(const Key('finance_bill_old-fee')),findsNothing);
    await tester.tap(find.byKey(const ValueKey('fee-subcategory-one_time')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Certificate Fee').last);
    await tester.pumpAndSettle();
    expect(repo.categoryCalls.last,'one_time/Certificate Fee/false');
    await tester.tap(find.text('Paid'));
    await tester.pumpAndSettle();
    expect(repo.categoryCalls.last,'one_time/Certificate Fee/true');
    expect(find.text('Collect'),findsNothing);
    expect(tester.takeException(),isNull);
  });

}
