import 'dart:math' as math;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'analytics_period.dart';
import 'finance_models.dart';

/// Compact exact financial figures, in integer paisa, not student records.
class BillingTotals {
  const BillingTotals({this.billed=0,this.paid=0,this.outstanding=0});
  final int billed,paid,outstanding;
  BillingTotals add(FinanceBill bill)=>BillingTotals(
    billed:billed+bill.amountMinor,paid:paid+bill.paidMinor,
    outstanding:outstanding+math.max(0,bill.remainingMinor));
  BillingTotals operator +(BillingTotals other)=>BillingTotals(
    billed:billed+other.billed,paid:paid+other.paid,
    outstanding:outstanding+other.outstanding);
}

class FinanceReportSummary {
  const FinanceReportSummary({required this.overview,required this.feesByMonth,
    required this.feesByCategory,required this.otherFeeTypes,required this.salary,
    required this.expenses,required this.nonSalaryCashDebits,required this.verifiedAt});
  final DateTime verifiedAt;
  final FinanceOverview overview;
  final Map<String,BillingTotals> feesByMonth,feesByCategory;
  final Map<String,int> otherFeeTypes;
  final BillingTotals salary,expenses;
  final int nonSalaryCashDebits;

  factory FinanceReportSummary.calculate(AnalyticsPeriod period,
      Iterable<FinanceEntry> ledger,Iterable<FinanceBill> fees,
      Iterable<FinanceBill> salaries,Iterable<FinanceBill> expenses){
    final credit=<String,int>{},debit=<String,int>{};
    final byMonth=<String,BillingTotals>{},byCategory=<String,BillingTotals>{};
    final other=<String,int>{};
    var nonSalaryDebits=0;
    final recent=<FinanceEntry>[];
    for(final e in ledger){
      final target=e.direction=='credit'?credit:debit;
      target.update(e.postedMonth,(v)=>v+e.amountMinor,ifAbsent:()=>e.amountMinor);
      if(e.direction=='debit'&&e.category!='salary')nonSalaryDebits+=e.amountMinor;
      recent.add(e);
      // Bound recent receipt retention independently of total history.
      recent.sort((a,b)=>(b.createdAt?.millisecondsSinceEpoch??0).compareTo(a.createdAt?.millisecondsSinceEpoch??0));
      if(recent.length>20)recent.removeLast();
    }
    var totalFees=const BillingTotals(),salary=const BillingTotals(),expense=const BillingTotals();
    for(final b in fees){
      totalFees=totalFees.add(b);
      byMonth[b.month]=(byMonth[b.month]??const BillingTotals()).add(b);
      byCategory[b.category]=(byCategory[b.category]??const BillingTotals()).add(b);
      if(b.category=='one_time'&&b.subcategory.isNotEmpty){
        other.update(b.subcategory,(v)=>v+b.amountMinor,ifAbsent:()=>b.amountMinor);
      }
    }
    for(final b in salaries){salary=salary.add(b);}
    for(final b in expenses){expense=expense.add(b);}
    final months=<String>{...credit.keys,...debit.keys};
    if(period.scope==AnalyticsScope.month)months.add(period.monthKey);
    if(period.scope==AnalyticsScope.year)for(var m=1;m<=12;m++)months.add(financeMonth(DateTime(period.year,m)));
    if(months.isEmpty)months.add(period.monthKey);
    final ordered=months.toList()..sort();
    return FinanceReportSummary(overview:FinanceOverview(
      months:List.unmodifiable(ordered.map((m)=>FinanceMonthSummary(month:m,creditsMinor:credit[m]??0,debitsMinor:debit[m]??0))),
      unpaidFeesMinor:totalFees.outstanding,unpaidSalariesMinor:salary.outstanding,
      unpaidExpensesMinor:expense.outstanding,recentEntries:List.unmodifiable(recent)),
      feesByMonth:Map.unmodifiable(byMonth),feesByCategory:Map.unmodifiable(byCategory),
      otherFeeTypes:Map.unmodifiable(other),salary:salary,expenses:expense,nonSalaryCashDebits:nonSalaryDebits,
      verifiedAt:DateTime.now());
  }
}

const attendanceReportStatuses=['present','absent','late','leave','unmarked'];
class AttendanceReportSummary {
  const AttendanceReportSummary({required this.registerCount,required this.counts,required this.trend});
  final int registerCount;
  final Map<String,int> counts;
  final Map<String,double?> trend;
}

/// Incremental accumulator avoids retaining individual student marks.
class AttendanceReportAccumulator {
  AttendanceReportAccumulator(this.period);
  final AnalyticsPeriod period;
  final _counts=<String,int>{};
  final _buckets=<String,List<int>>{};
  int _registers=0;
  void addRegister(String date,Iterable<Object?> statuses){
    _registers++;
    final bucket=date.length==10?
      period.scope==AnalyticsScope.all?date.substring(0,4):
      period.scope==AnalyticsScope.year?date.substring(0,7):date:null;
    final count=bucket==null?null:_buckets.putIfAbsent(bucket,()=>[0,0]);
    for(final status in statuses){
      if(status is! String||!attendanceReportStatuses.contains(status))continue;
      _counts.update(status,(v)=>v+1,ifAbsent:()=>1);
      if(count!=null&&status!='unmarked'){
        count[1]++;
        if(status=='present'||status=='late')count[0]++;
      }
    }
  }
  AttendanceReportSummary finish()=>AttendanceReportSummary(
    registerCount:_registers,counts:Map.unmodifiable(_counts),
    trend:Map.unmodifiable({for(final e in _buckets.entries)e.key:e.value[1]==0?null:e.value[0]*100/e.value[1]}));
}

/// One report batch per dashboard instance, not a process-global financial
/// cache. All readers share an in-flight request for the exact same period.
/// Results expire after five minutes; refresh and role disposal invalidate
/// old requests. The server remains responsible for read authorization.
class SchoolReportBatch {
  SchoolReportBatch({FirebaseFirestore? db,FirebaseAuth? auth}):_givenDb=db,_givenAuth=auth;
  final FirebaseFirestore? _givenDb;
  final FirebaseAuth? _givenAuth;
  FirebaseFirestore get _db=>_givenDb??FirebaseFirestore.instance;
  FirebaseAuth get _auth=>_givenAuth??FirebaseAuth.instance;
  final _finance=ReportMemo<FinanceReportSummary>();
  final _attendance=ReportMemo<AttendanceReportSummary>();
  int _generation=0;
  bool _disposed=false;
  String? _uid;
  void invalidate(){_generation++;_finance.clear();_attendance.clear();}
  void dispose(){_disposed=true;invalidate();}
  String _account(){
    final uid=_auth.currentUser?.uid;
    if(_disposed||uid==null)throw StateError('Sign in again to view school analytics.');
    if(_uid!=uid){invalidate();_uid=uid;}
    return uid;
  }
  void _check(String uid,int generation){
    if(_disposed||_auth.currentUser?.uid!=uid||_generation!=generation){
      throw StateError('Analytics session changed. Refresh the report.');
    }
  }
  Future<FinanceReportSummary> finance(AnalyticsPeriod period){
    final uid=_account(),generation=_generation;
    return _finance.load(period,()async{
      void check()=>_check(uid,generation);
      final rows=await Future.wait([
        for(final name in ['finance_ledger','finance_fee_bills','finance_salary_bills','finance_recurring_bills'])
          analyticsDocuments(period.constrain(_db.collection(name),name=='finance_ledger'?'postedMonth':'month'),checkAccount:check),
      ]);
      check();
      return FinanceReportSummary.calculate(period,rows[0].map(FinanceEntry.fromSnapshot),
        rows[1].map(FinanceBill.fromSnapshot),rows[2].map(FinanceBill.fromSnapshot),rows[3].map(FinanceBill.fromSnapshot));
    }).then((value){_check(uid,generation);return value;});
  }
  Future<AttendanceReportSummary> attendance(AnalyticsPeriod period){
    final uid=_account(),generation=_generation;
    return _attendance.load(period,()async{
      void check()=>_check(uid,generation);
      final days=await analyticsDocuments(period.constrain(_db.collection('attendance_days'),'date',days:true),
        checkAccount:check,limit:20000);
      final summary=AttendanceReportAccumulator(period);
      // Limit the number of simultaneous register requests. Keep only
      // counts after each batch and fail, rather than publish partial data.
      var marksRead=0;
      for(var i=0;i<days.length;i+=8){
        check();
        final chunk=days.skip(i).take(8).toList();
        final marks=await Future.wait(chunk.map((d)=>d.reference.collection('marks').get(const GetOptions(source:Source.server)).timeout(const Duration(seconds:30))));
        check();
        for(var j=0;j<chunk.length;j++){
          marksRead+=marks[j].docs.length;
          if(marksRead>50000)throw StateError('Attendance report exceeds the safe read limit. Select a smaller period.');
          summary.addRegister((chunk[j].data()['date']??'').toString(),
            marks[j].docs.map((d)=>d.data()['status']));
        }
      }
      return summary.finish();
    }).then((value){_check(uid,generation);return value;});
  }
}

/// Single-flight memoization with bounded lifetime and no caching failures.
class ReportMemo<T> {
  ReportMemo({DateTime Function()? clock}):_clock=clock??DateTime.now;
  final DateTime Function() _clock;
  final _entries=<AnalyticsPeriod,({Future<T> future,DateTime? savedAt})>{};
  static const freshness=Duration(minutes:5);
  Future<T> load(AnalyticsPeriod period,Future<T> Function() loader){
    final old=_entries[period],now=_clock();
    if(old!=null&&(old.savedAt==null||
        !now.isBefore(old.savedAt!)&&now.difference(old.savedAt!)<freshness))return old.future;
    // Keep at most four periods, independent of the database size.
    if(_entries.length>=4&&!_entries.containsKey(period))_entries.remove(_entries.keys.first);
    late final Future<T> future;
    future=Future<T>.sync(loader).then((value){
      if(identical(_entries[period]?.future,future))_entries[period]=(future:future,savedAt:_clock());
      return value;
    },onError:(Object error,StackTrace stack){
      if(identical(_entries[period]?.future,future))_entries.remove(period);
      Error.throwWithStackTrace(error,stack);
    });
    _entries[period]=(future:future,savedAt:null);
    return future;
  }
  void clear()=>_entries.clear();
}
