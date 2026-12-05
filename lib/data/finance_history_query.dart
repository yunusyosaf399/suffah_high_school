import 'package:cloud_firestore/cloud_firestore.dart';
import 'school_download_history.dart';
import 'analytics_period.dart';

/// Valid finance bills have status unpaid, partial or paid. Use two
/// disjoint indexed queries rather than an OR with a month inequality:
/// outstanding legacy bills must not disappear merely because a date is
/// missing, and an old unpaid bill must never be capped by the paid history.
const financeOutstandingStatuses=['unpaid','partial'];
const financeHistoryBranchLimit=1000;
bool financeHistoryCategory(String key)=>key.startsWith('Fee bills')||
    key=='Salary bills'||key=='My salary bills';

({String from,String to})? financeHistoryMonths(SchoolDownloadHistory history,DateTime now){
  final range=schoolHistoryDateRange(history,now);
  return range==null?null:(from:range.from.substring(0,7),to:range.to.substring(0,7));
}
bool financeMonthsCover(({String from,String to})? available,({String from,String to})? requested)=>
    available==null||requested!=null&&requested.from.compareTo(available.from)>=0&&requested.to.compareTo(available.to)<=0;
bool financeMonthInRange(Object? month,({String from,String to})? range)=>
    range==null||month is String&&month.compareTo(range.from)>=0&&month.compareTo(range.to)<=0;

Query<Map<String,dynamic>> financeOutstandingQuery(Query<Map<String,dynamic>> base)=>
    base.where('status',whereIn:financeOutstandingStatuses);
Query<Map<String,dynamic>> financePaidHistoryQuery(Query<Map<String,dynamic>> base,
    ({String from,String to})? months){
  final paid=base.where('status',isEqualTo:'paid');
  if(months==null)return paid;
  return paid.where('month',isGreaterThanOrEqualTo:months.from)
    .where('month',isLessThanOrEqualTo:months.to).orderBy('month');
}

/// A read-only financial register combines separately verified disjoint
/// branches. Defensively deduplicate a status transition observed between
/// events; prefer the newest paid balance rather than an older outstanding
/// snapshot. No transaction may use these snapshots as authority.
List<T> mergeFinanceHistory<T>(Iterable<T> outstanding,Iterable<T> paid,
    String Function(T) id,Map<String,dynamic> Function(T) data){
  final rows=<String,T>{};
  for(final row in [...outstanding,...paid]){
    final old=rows[id(row)];
    if(old==null){rows[id(row)]=row;continue;}
    final prior=data(old),next=data(row);
    final oldPaid=prior['paidMinor'],newPaid=next['paidMinor'];
    if(oldPaid is num&&newPaid is num&&newPaid<oldPaid)continue;
    rows[id(row)]=row;
  }
  return rows.values.toList();
}

({String from,String to})? financeAnalyticsMonths(AnalyticsPeriod period)=>
    period.fromMonth==null?null:(from:period.fromMonth!,to:period.toMonth!);

/// Explicit history reads are cursor-paginated. The existing analytics
/// pagination safety limit throws instead of quietly omitting records.
Future<List<QueryDocumentSnapshot<Map<String,dynamic>>>> readFinanceHistory(
    Query<Map<String,dynamic>> base,{required bool includePaid,
    ({String from,String to})? months,required void Function() checkAccount})async{
  checkAccount();
  final parts=await Future.wait([
    analyticsDocuments(financeOutstandingQuery(base),checkAccount:checkAccount),
    if(includePaid)analyticsDocuments(financePaidHistoryQuery(base,months),checkAccount:checkAccount),
  ]);
  checkAccount();
  return mergeFinanceHistory<QueryDocumentSnapshot<Map<String,dynamic>>>(parts[0],parts.length>1?parts[1]:const [],(d)=>d.id,(d)=>d.data());
}
