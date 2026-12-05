import 'dart:async';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'school_downloads.dart';
import 'school_download_history.dart';
import 'parent_attendance_query.dart';

/// Session-only read cache. Never trust a disk snapshot from a previous user.
/// Firestore remains the source of truth; no writes are queued here.
class SchoolSyncSession extends ChangeNotifier {
  SchoolSyncSession._(){SchoolDownloads.instance.addListener(_scheduleParentQueries);}
  static final instance=SchoolSyncSession._();
  String? _scope;
  String? _uid;
  int _generation=0;
  bool _profileVerified=false;
  bool _requestedVerified=false;
  final _lastServer=<String,QuerySnapshot<Map<String,dynamic>>>{};
  final _subscriptions=<StreamSubscription<QuerySnapshot<Map<String,dynamic>>>>[];
  // Operational snapshots already own the document data. Do not retain a
  // second map of every full record just to count and size the cache.
  final _estimatedCategoryBytes=<String,int>{};
  final _snapshots=<String,List<QueryDocumentSnapshot<Map<String,dynamic>>>>{};
  final _errors=<String,String>{};
  final _updated=<String,DateTime>{};
  // A small number of explicitly opened mark registers may remain live for
  // this verified session. Do not prefetch every examination's marks.
  final _onDemandQueries=<String,Query<Map<String,dynamic>>>{};
  static const _maxMarkRegisters=6;
  bool _enabled=true;
  String? _requestedScope;
  String? _requestedUid;
  Map<String,Query<Map<String,dynamic>>> _requestedQueries={};
  Map<String,Query<Map<String,dynamic>>>? _parentBaseQueries;
  String? _parentQuerySignature;
  bool _parentReconcileScheduled=false;
  Timer? _parentHistoryTimer;
  bool get enabled=>_enabled;
  List<String> get categories=>List.unmodifiable([..._requestedQueries.keys,..._onDemandQueries.keys]);
  Map<String,int> get counts=>{for(final e in _snapshots.entries)e.key:e.value.length};
  Map<String,String> get errors=>Map.unmodifiable(_errors);
  Map<String,DateTime> get updated=>Map.unmodifiable(_updated);
  int get estimatedBytes {
    // Encode only categories whose verified data changed, and only when
    // storage settings actually request the estimate.
    var total=0;
    for(final entry in _snapshots.entries){
      total+=_estimatedCategoryBytes.putIfAbsent(entry.key,(){
        try{
          return utf8.encode(jsonEncode({for(final doc in entry.value)doc.id:doc.data()},
            toEncodable:(value)=>value.toString())).length;
        }catch(_){return 0;}
      });
    }
    return total;
  }
  bool get _sameAccount=>_uid!=null&&_uid==FirebaseAuth.instance.currentUser?.uid;
  bool get verified=>_profileVerified&&_sameAccount;
  /// True only for a currently server-confirmed operational query. A disk
  /// snapshot or an SDK cache-only event never enables editing.
  bool hasLiveCategory(String key)=>_enabled&&verified&&
      !_errors.containsKey(key)&&_snapshots.containsKey(key);
  /// Queue a local download from the currently verified query, without
  /// restarting all Firestore listeners or spending additional reads.
  bool saveLiveDownload(String key){
    if(key.startsWith('Attendance · ')&&_parentBaseQueries!=null){
      _reconcileParentQueries();
      if(!_parentHistoryCurrent)return false;
    }
    if(!hasLiveCategory(key)||!SchoolDownloads.instance.categoryEnabled(key))return false;
    SchoolDownloads.instance.record(key,_snapshots[key]!);
    return true;
  }
  /// Reuse an identical, verified query without another Firestore listener.
  /// A query from a different Firebase app or with different filters cannot match.
  Stream<List<QueryDocumentSnapshot<Map<String,dynamic>>>>? watchQuery(
      Query<Map<String,dynamic>> query){
    if(!_sameAccount||!_enabled)return null;
    final matches=[..._requestedQueries.entries,..._onDemandQueries.entries].where((e)=>e.value==query);
    if(matches.isEmpty)return null;
    final key=matches.first.key;
    final generation=_generation;
    // Register before emitting so a change cannot be lost between initial
    // delivery and subscription. Invalidate instead of returning stale rows.
    late StreamController<List<QueryDocumentSnapshot<Map<String,dynamic>>>> controller;
    var hasValue=false;
    List<QueryDocumentSnapshot<Map<String,dynamic>>>? previous;
    void publish(){
      if(controller.isClosed)return;
      if(generation!=_generation||!_sameAccount||!_enabled){
        controller.addError(StateError('School session changed. Reopen this screen.'));
        unawaited(controller.close());return;
      }
      if(!_profileVerified){
        if(hasValue){hasValue=false;previous=null;controller.addError(StateError('Waiting for verified school account.'));}
        return;
      }
      if(_errors.containsKey(key)){
        controller.addError(StateError(_errors[key]!));return;
      }
      final current=_snapshots[key];
      if(current==null){
        if(hasValue){hasValue=false;previous=null;controller.addError(StateError('Waiting for verified school records.'));}
        return;
      }
      if(identical(current,previous))return;
      previous=current;hasValue=true;controller.add(current);
    }
    controller=StreamController(onListen:(){addListener(publish);publish();},
      onCancel:(){removeListener(publish);});
    return controller.stream.timeout(const Duration(seconds:15),onTimeout:(sink){
      if(!hasValue)sink.addError(TimeoutException('Unable to verify school records with the server.'));
    });
  }
  /// Return a complete, already verified result for an identical bounded
  /// query, or null so callers can retain their full server pagination.
  /// A result at the bound may have more records and must not be reused as
  /// a complete historical report. Use only after checking account access.
  List<QueryDocumentSnapshot<Map<String,dynamic>>>? completeReadOnly(
      Query<Map<String,dynamic>> query,{required int bound,required String uid}){
    if(!_enabled||!verified||_uid!=uid||bound<=0)return null;
    final matches=_requestedQueries.entries.where((e)=>e.value==query);
    if(matches.isEmpty)return null;
    final key=matches.first.key;
    final docs=_snapshots[key];
    if(_errors.containsKey(key)||docs==null||docs.length>=bound)return null;
    return docs;
  }
  /// Reuse a complete verified child snapshot only when its actual server
  /// bounds cover the requested report. Never infer completeness from a
  /// locally filtered download or a result at the cap.
  List<QueryDocumentSnapshot<Map<String,dynamic>>>? completeParentAttendance(
      String childId,Query<Map<String,dynamic>> base,SchoolDownloadHistory history,
      DateTime now,{required String uid}){
    if(!_enabled||!verified||_uid!=uid||!_parentHistoryCurrent)return null;
    final key='Attendance · $childId';
    if(_parentBaseQueries?[key]!=base||_errors.containsKey(key))return null;
    final available=_parentHistory;
    final docs=_snapshots[key];
    if(available==null||docs==null||docs.length>=1000||
        !schoolHistoryCovers(available,history,now))return null;
    return List.unmodifiable(docs.where((doc)=>schoolHistoryIncludes(key,doc.data(),history,now)));
  }
  /// Only for read-only screen streams. Transactions and explicit server
  /// refreshes must continue to use Source.server or transactions directly.
  Stream<List<QueryDocumentSnapshot<Map<String,dynamic>>>> watchReadOnly(
      Query<Map<String,dynamic>> query) async* {
    final shared=watchQuery(query);
    if(shared!=null){
      yield* shared;
      return;
    }
    var received=false;
    await for(final snapshot in query.snapshots(includeMetadataChanges:true)
        .where((s)=>!s.metadata.isFromCache&&!s.metadata.hasPendingWrites)
        .timeout(const Duration(seconds:15),onTimeout:(sink){
          if(!received){
            sink.addError(TimeoutException('Unable to verify school records with the server.'));
            sink.close();
          }
        })){
      received=true;
      yield List.unmodifiable(snapshot.docs);
    }
  }
  /// Read-only paper results. Never use these snapshots to seed editable
  /// marks, submit a paper or issue an official result card.
  Stream<List<QueryDocumentSnapshot<Map<String,dynamic>>>> watchExamMarks(
      CollectionReference<Map<String,dynamic>> marks) async* {
    final uid=FirebaseAuth.instance.currentUser?.uid;
    if(uid==null)throw StateError('Sign in to view examination marks.');
    final query=marks.limit(1001);
    if(verified&&_enabled&&_uid==uid){
      final key='Examination marks · '+marks.path;
      if(!_onDemandQueries.containsKey(key)&&_onDemandQueries.length<_maxMarkRegisters){
        _onDemandQueries[key]=query;
        _subscribe(key,query,_generation);
        notifyListeners();
      }
    }
    await for(final docs in watchReadOnly(query)){
      if(FirebaseAuth.instance.currentUser?.uid!=uid){
        throw StateError('School account changed.');
      }
      if(docs.length>=1001){
        throw StateError('This examination exceeds the supported marks register size.');
      }
      yield docs;
    }
  }
  void clear(){
    _generation++;
    for(final subscription in _subscriptions){unawaited(subscription.cancel());}
    _subscriptions.clear();_onDemandQueries.clear();
    _estimatedCategoryBytes.clear();_snapshots.clear();_errors.clear();_updated.clear();_lastServer.clear();
    _uid=null;_scope=null;_profileVerified=false;
    notifyListeners();
  }
  void endSession(){
    _parentBaseQueries=null;_parentQuerySignature=null;_parentHistoryTimer?.cancel();_parentHistoryTimer=null;
    _requestedScope=null;_requestedUid=null;_requestedQueries={};_requestedVerified=false;
    clear();
  }
  void setEnabled(bool value){
    _enabled=value;
    if(!value){clear();return;}
    restart();
  }
  void restart(){
    final scope=_requestedScope,uid=_requestedUid;
    if(scope==null||uid==null||!_requestedVerified){notifyListeners();return;}
    clear();
    if(_parentBaseQueries!=null){_reconcileParentQueries();return;}
    start(scope,uid,_requestedQueries);
  }

  SchoolDownloadHistory? get _parentHistory{
    final uid=_requestedUid,scope=_requestedScope;
    if(_parentBaseQueries==null||uid==null||scope==null)return null;
    final downloads=SchoolDownloads.instance;
    return downloads.supported?downloads.queryHistory(uid,scope):parentAutomaticHistory;
  }
  String _historySignature(SchoolDownloadHistory history,DateTime now){
    final range=schoolHistoryDateRange(history,now);
    return range==null?'all':'${range.from}/${range.to}';
  }
  bool get _parentHistoryCurrent{
    final history=_parentHistory;
    return history!=null&&_parentQuerySignature==_historySignature(history,schoolHistoryNow());
  }
  void _scheduleParentQueries(){
    if(_parentBaseQueries==null||_parentReconcileScheduled)return;
    _parentReconcileScheduled=true;
    scheduleMicrotask((){
      _parentReconcileScheduled=false;
      _reconcileParentQueries();
    });
  }
  void _reconcileParentQueries(){
    final base=_parentBaseQueries,scope=_requestedScope,uid=_requestedUid;
    if(base==null||scope==null||uid==null||!_enabled||!_requestedVerified||
        FirebaseAuth.instance.currentUser?.uid!=uid)return;
    final history=_parentHistory;
    if(history==null)return;
    final now=schoolHistoryNow();
    final signature=_historySignature(history,now);
    final queries={
      for(final entry in base.entries) entry.key:entry.key.startsWith('Attendance · ')?
        parentAttendanceHistoryQuery(entry.value,history,now).limit(1000):entry.value,
    };
    if(_scope==scope&&_uid==uid&&_parentQuerySignature==signature&&mapEquals(queries,_requestedQueries)){
      if(!_profileVerified){
        _profileVerified=true;
        for(final entry in _lastServer.entries){_acceptServerSnapshot(entry.key,entry.value);}
        notifyListeners();
      }
      return;
    }
    // A changed window is a new bounded snapshot, never a continuation of
    // the old result. Full history is fetched only if explicitly selected.
    _parentQuerySignature=signature;
    startAfterParentChange(scope,uid,queries);
  }
  void startAfterParentChange(String scope,String uid,Map<String,Query<Map<String,dynamic>>> queries){
    clear();
    start(scope,uid,queries);
  }

  void startForAccount(String scope,String uid,String role,Map<String,dynamic> account,{bool serverVerified=true}){
    final db=FirebaseFirestore.instance;
    final permissions=account['permissions'];
    bool allowed(String key)=>permissions is! Map||permissions[key]!=false;
    final queries=<String,Query<Map<String,dynamic>>>{};
    // Keep prefetch bounded; these are read-only snapshots, not a bulk export.
    if(role=='owner'||role=='principal'){
      queries['Classes']=db.collection('classes').orderBy('sortKey');
      queries['Students']=db.collection('students').orderBy('fullName').limit(1000);
      queries['Staff']=db.collection('staff').orderBy('searchName').limit(500);
      queries['Fee bills']=db.collection('finance_fee_bills').orderBy('createdAt',descending:true).limit(1000);
      queries['Salary bills']=db.collection('finance_salary_bills').limit(600);
      if(role=='owner'||allowed('principal_exams')){
        queries['Examinations']=db.collection('examinations');
        queries['Classwork']=db.collection('classwork');
      }
    }else if(role=='examiner'){
      queries['Examinations']=db.collection('examinations');
      queries['Classwork']=db.collection('classwork');
    }else if(role=='parent'){
      final ids=(account['linkedStudentIds'] as List? ?? []).whereType<String>().toSet();
      for(final id in ids){
        if(id.isEmpty||id.contains('/'))continue;
        if(allowed('parent_fees'))queries['Fee bills · '+id]=db.collection('finance_fee_bills').where('studentId',isEqualTo:id).limit(1000);
        if(allowed('parent_attendance'))queries['Attendance · '+id]=db.collection('parent_attendance').doc(id).collection('days');
      }
    }else if(role=='teacher'){
      final id=account['staffId'];
      if(id is String&&id.isNotEmpty){
        if(allowed('teacher_academics'))queries['My examinations']=db.collection('examinations').where('staffId',isEqualTo:id).where('active',isEqualTo:true).limit(1000);
        if(allowed('teacher_classwork'))queries['My classwork']=db.collection('classwork').where('staffId',isEqualTo:id);
      }
      if(id is String&&id.isNotEmpty&&allowed('teacher_payroll')){
        queries['My salary bills']=db.collection('finance_salary_bills').where('staffId',isEqualTo:id).limit(1000);
      }
    }
    if(role=='parent'){
      final same=_scope==scope&&_uid==uid;
      if(!same){clear();_parentQuerySignature=null;_requestedQueries=Map.of(queries);}
      _parentBaseQueries=Map.of(queries);
      _requestedScope=scope;_requestedUid=uid;_requestedVerified=serverVerified;
      if(same&&!serverVerified){
        _profileVerified=false;_estimatedCategoryBytes.clear();_snapshots.clear();_updated.clear();notifyListeners();
      }
      SchoolDownloads.instance.activate(uid,scope,queries.keys,verified:serverVerified,defaultHistory:parentAutomaticHistory);
      _parentHistoryTimer??=Timer.periodic(const Duration(minutes:15),(_)=>_scheduleParentQueries());
      _scheduleParentQueries();
      return;
    }
    _parentBaseQueries=null;_parentQuerySignature=null;_parentHistoryTimer?.cancel();_parentHistoryTimer=null;
    SchoolDownloads.instance.activate(uid,scope,queries.keys,verified:serverVerified);
    _requestedScope=scope;_requestedUid=uid;_requestedQueries=Map.of(queries);
    _requestedVerified=serverVerified;
    if(_scope==scope&&_uid==uid&&_enabled){
      // Cache-only metadata from the user profile is not a new account.
      // Keep the existing server listeners, but hide operational snapshots
      // until the very same scope is confirmed again by the server.
      if(!serverVerified){
        _profileVerified=false;
        _estimatedCategoryBytes.clear();_snapshots.clear();_updated.clear();
        notifyListeners();
      }else if(!_profileVerified){
        _profileVerified=true;
        for(final entry in _lastServer.entries){
          _acceptServerSnapshot(entry.key,entry.value);
        }
        notifyListeners();
      }
      return;
    }
    if(serverVerified){start(scope,uid,queries);}
    else{clear();}
  }
  void start(String scope,String uid,Map<String,Query<Map<String,dynamic>>> queries){
    if(FirebaseAuth.instance.currentUser?.uid!=uid)return;
    _requestedScope=scope;_requestedUid=uid;_requestedQueries=Map.of(queries);_requestedVerified=true;
    if(!_enabled)return;
    if(_scope==scope)return;
    clear();_scope=scope;_uid=uid;_profileVerified=true;
    final generation=_generation;
    for(final entry in queries.entries){
      _subscribe(entry.key,entry.value,generation);
    }
    notifyListeners();
  }
  void _acceptServerSnapshot(String key,QuerySnapshot<Map<String,dynamic>> snapshot){
        final previous=_snapshots[key];
        final docs=snapshot.docs;
        // The SDK exposes an authoritative ordered result. Retain the old
        // list on metadata-only events, rather than duplicating full maps.
        final changed=previous==null||snapshot.docChanges.isNotEmpty||
          previous.length!=docs.length||!listEquals(previous.map((d)=>d.id).toList(),docs.map((d)=>d.id).toList());
        if(changed){
          _snapshots[key]=List.unmodifiable(docs);
          _estimatedCategoryBytes.remove(key);
        }
        _updated[key]=DateTime.now();_errors.remove(key);
        if(!key.startsWith('Attendance · ')||_parentBaseQueries==null||_parentHistoryCurrent){
          SchoolDownloads.instance.record(key,docs);
        }
        notifyListeners();
  }

  void _subscribe(String key,Query<Map<String,dynamic>> query,int generation){
    final subscription=query.snapshots(includeMetadataChanges:true).listen((snapshot){
        if(generation!=_generation||!_sameAccount)return;
        if(snapshot.metadata.isFromCache||snapshot.metadata.hasPendingWrites){
          _lastServer.remove(key);
          _estimatedCategoryBytes.remove(key);_snapshots.remove(key);_updated.remove(key);notifyListeners();return;
        }
        // Do not republish a query until the account profile is verified.
        // On reconnect, its latest server-confirmed event can be reused
        // without creating an additional query listener.
        _lastServer[key]=snapshot;
        if(_profileVerified)_acceptServerSnapshot(key,snapshot);
      },onError:(Object error){
        if(generation!=_generation||!_sameAccount)return;
        _lastServer.remove(key);
        _estimatedCategoryBytes.remove(key);_snapshots.remove(key);_updated.remove(key);
        _errors[key]='Server access unavailable';
        // A temporary connection failure does not revoke a previously
        // verified read-only download. Authorization and unknown errors do.
        if(error is! FirebaseException||
            !['unavailable','deadline-exceeded','network-request-failed'].contains(error.code)){
          SchoolDownloads.instance.invalidate(key);
        }
        notifyListeners();
      });
    _subscriptions.add(subscription);
  }
}
