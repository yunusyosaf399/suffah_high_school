import 'school_download_history.dart';

/// Metadata is always refreshed from an authorized active-assessment query.
/// Old classwork score registers can still be downloaded by opening them.
bool teacherAutoPrefetchRegister(String kind,Map<String,dynamic> data,DateTime schoolNow){
  if(data['active']!=true)return false;
  if(kind=='exam')return (data['resultStatus']??'draft')=='draft';
  if(kind!='classwork')return false;
  final due=schoolHistoryDate(data['dueDate']);
  if(due==null)return true; // do not silently exclude undated active work
  final earliest=DateTime(schoolNow.year,schoolNow.month,schoolNow.day-30);
  return !due.isBefore(earliest);
}

/// A short refresh interval avoids repeating every populated score register
/// on each login. No authorization lease is extended by a cache hit.
const teacherScorePrefetchFreshness=Duration(hours:6);
bool teacherScorePrefetchFresh(Map<String,dynamic>? cache,String signature,DateTime now){
  final saved=cache?['savedAt'];
  if(saved is! int||cache?['prefetchSignature']!=signature||cache?['scores'] is! Map)return false;
  final age=now.millisecondsSinceEpoch-saved;
  return age>=0&&age<teacherScorePrefetchFreshness.inMilliseconds;
}
