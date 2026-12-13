import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'school_downloads.dart';
import 'analytics_period.dart';
import 'school_user_service.dart';

String dashboardPeriodKey(AnalyticsPeriod p)=>'${p.scope.name}/${p.year}/${p.month}';

/// Owner dashboard only. Firestore delivers changed documents; the ten-second
/// UI tick never executes an unconditional full collection read.
class DashboardLiveCache {
  DashboardLiveCache({required this.onChanged});
  final void Function(Set<String>) onChanged;
  final _entries=<String,_DashboardQuery>{};
  final _dirty=<String>{};
  final _restored=<String>{};
  final _registers=<String,({Object? version,Future<List<QueryDocumentSnapshot<Map<String,dynamic>>>> rows})>{};
  Timer? _timer;
  StreamSubscription<User?>? _authChanges;
  String? _uid;
  bool _closed=false;
  int _generation=0;
  bool get _valid=>!_closed&&_uid!=null&&FirebaseAuth.instance.currentUser?.uid==_uid;

  void start(){
    if(_closed)return;
    _uid=FirebaseAuth.instance.currentUser?.uid;
    _authChanges??=FirebaseAuth.instance.authStateChanges().listen((u){
      if(u?.uid!=_uid){reset();_uid=null;onChanged({'finance','attendance','inventory','exams','academic'});}
    });
    _timer??=Timer.periodic(const Duration(seconds:10),(_)=>flush());
  }
  void flush(){
    if(!_valid||_dirty.isEmpty)return;
    final changed=Set<String>.of(_dirty);_dirty.clear();onChanged(changed);
  }
  void reset(){
    _generation++;
    for(final e in _entries.values){e.close();}
    _entries.clear();_registers.clear();_dirty.clear();_restored.clear();
  }
  void dispose(){
    _closed=true;_timer?.cancel();unawaited(_authChanges?.cancel());reset();
  }
  void _check(){if(!_valid)throw StateError('Dashboard account changed.');}

  Future<List<QueryDocumentSnapshot<Map<String,dynamic>>>> read(
    String group,String key,Query<Map<String,dynamic>> query,{int limit=50000}) async{
    _check();
    final gen=_generation;
    final id='$group/$key';
    final existing=_entries[id];
    if(existing!=null){
      final rows=await existing.read();
      _check();if(gen!=_generation)throw StateError('Dashboard period changed.');
      return rows;
    }
    // One subscription per selected-period query, shared by all charts.
    final entry=_DashboardQuery();
    _entries[id]=entry;
    entry.subscription=query.limit(limit+1).snapshots(includeMetadataChanges:true).listen((snapshot){
      if(!_valid||gen!=_generation||!identical(_entries[id],entry))return;
      if(snapshot.metadata.isFromCache||snapshot.metadata.hasPendingWrites){entry.needsComparison=true;return;}
      if(snapshot.docs.length>limit){
        entry.fail(StateError('Dashboard query exceeds its safe limit. Select a smaller period.'));
        _dirty.add(group);return;
      }
      final hadValue=entry.rows!=null;
      final recovered=entry.error!=null;
      final changed=entry.rows!=null&&(snapshot.docChanges.isNotEmpty||entry.needsComparison)&&!sameDashboardDocuments(entry.rows!,snapshot.docs);
      entry.needsComparison=false;
      entry.accept(snapshot.docs);
      if(recovered||(hadValue&&changed)||entry.timedOut){entry.timedOut=false;_dirty.add(group);}
    },onError:(Object error,StackTrace stack){
      if(!_valid||gen!=_generation)return;
      entry.fail(error);
      _dirty.add(group);
      // Terminal stream errors are retried on the next dirty-section load.
      if(identical(_entries[id],entry))_entries.remove(id);
      entry.close();
    });
    final rows=await entry.read();
    _check();if(gen!=_generation)throw StateError('Dashboard period changed.');
    return rows;
  }

  /// Return the last encrypted aggregate immediately when available. Establish
  /// the server listeners concurrently; the next coalesced update replaces it.
  Future<T> aggregate<T>(String group,String report,String period,
      Future<T> Function() load,Map<String,dynamic> Function(T) encode,
      T Function(Map<String,dynamic>) decode)async{
    _check();
    final uid=_uid!,generation=_generation;
    bool current()=>_valid&&_generation==generation;
    final store=SchoolDownloads.instance;
    Future<T> live()async{
      final value=await load();
      if(!current())throw StateError('Dashboard period changed.');
      if(uid==schoolOwnerUid)unawaited(store.saveDashboardAggregate(uid,report,period,encode(value)).catchError((Object _){ }));
      return value;
    }
    if(uid!=schoolOwnerUid||!_restored.add('$report/$period'))return live();
    final fresh=live();
    unawaited(fresh.then<void>((_) {},onError:(Object _,StackTrace __){}));
    final saved=await store.readDashboardAggregate(uid,report,period).timeout(const Duration(seconds:2),onTimeout:()=>null);
    if(!current())throw StateError('Dashboard period changed.');
    if(saved!=null){
      try{
        final value=decode(saved);
        unawaited(fresh.then<void>((_){if(current())_dirty.add(group);},
          onError:(Object _,StackTrace __){if(current())_dirty.add(group);}));
        return value;
      }catch(_){/* Invalid or outdated aggregate: use verified live data. */}
    }
    return fresh;
  }

  /// Normal attendance writes update the parent register's lastEditedAt in
  /// the same batch. Only a changed register needs a fresh marks query.
  Future<List<QueryDocumentSnapshot<Map<String,dynamic>>>> register(
    QueryDocumentSnapshot<Map<String,dynamic>> day) async{
    _check();
    final generation=_generation,path=day.reference.path,version=day.data()['lastEditedAt'];
    final old=_registers[path];
    if(version!=null&&old!=null&&old.version==version)return old.rows;
    final future=day.reference.collection('marks').get(const GetOptions(source:Source.server))
      .timeout(const Duration(seconds:30)).then((s){
        _check();if(generation!=_generation)throw StateError('Dashboard period changed.');
        return s.docs;
      });
    _registers[path]=(version:version,rows:future);
    try{return await future;}catch(_){
      if(identical(_registers[path]?.rows,future))_registers.remove(path);
      rethrow;
    }
  }
}

class _DashboardQuery {
  _DashboardQuery();
  bool needsComparison=false,timedOut=false;
  List<QueryDocumentSnapshot<Map<String,dynamic>>>? rows;
  Object? error;
  StreamSubscription<QuerySnapshot<Map<String,dynamic>>>? subscription;
  final _first=Completer<List<QueryDocumentSnapshot<Map<String,dynamic>>>>();
  Future<List<QueryDocumentSnapshot<Map<String,dynamic>>>> read(){
    if(error!=null)return Future.error(error!);
    if(rows!=null)return Future.value(rows!);
    return _first.future.timeout(const Duration(seconds:30),onTimeout:(){timedOut=true;throw TimeoutException('Waiting for verified dashboard data.');});
  }
  void accept(List<QueryDocumentSnapshot<Map<String,dynamic>>> value){
    rows=List.unmodifiable(value);error=null;
    if(!_first.isCompleted)_first.complete(rows!);
  }
  void fail(Object e){
    error=e;rows=null;
    if(!_first.isCompleted)_first.completeError(e);
  }
  void close(){
    unawaited(subscription?.cancel());
    rows=null;
    if(!_first.isCompleted)_first.completeError(StateError('Dashboard query closed.'));
  }
}

bool _sameValue(Object? a,Object? b){
  if(identical(a,b))return true;
  if(a is Map&&b is Map)return a.length==b.length&&a.keys.every((k)=>b.containsKey(k)&&_sameValue(a[k],b[k]));
  if(a is List&&b is List)return a.length==b.length&&List.generate(a.length,(i)=>_sameValue(a[i],b[i])).every((v)=>v);
  return a==b;
}
@visibleForTesting
bool sameDashboardDocuments(List<QueryDocumentSnapshot<Map<String,dynamic>>> a,List<QueryDocumentSnapshot<Map<String,dynamic>>> b){
  if(a.length!=b.length)return false;
  final byId={for(final d in a)d.id:d.data()};
  return b.every((d)=>byId.containsKey(d.id)&&_sameValue(byId[d.id],d.data()));
}
