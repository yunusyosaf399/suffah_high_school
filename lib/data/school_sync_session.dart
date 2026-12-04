import 'dart:async';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

/// Session-only read cache. Never trust a disk snapshot from a previous user.
/// Firestore remains the source of truth; no writes are queued here.
class SchoolSyncSession extends ChangeNotifier {
  SchoolSyncSession._();
  static final instance=SchoolSyncSession._();
  String? _scope;
  String? _uid;
  int _generation=0;
  final _subscriptions=<StreamSubscription<QuerySnapshot<Map<String,dynamic>>>>[];
  final _records=<String,Map<String,Map<String,dynamic>>>{};
  final _errors=<String,String>{};
  final _updated=<String,DateTime>{};
  bool _enabled=true;
  String? _requestedScope;
  String? _requestedUid;
  Map<String,Query<Map<String,dynamic>>> _requestedQueries={};
  bool get enabled=>_enabled;
  Map<String,int> get counts=>{for(final e in _records.entries)e.key:e.value.length};
  Map<String,String> get errors=>Map.unmodifiable(_errors);
  Map<String,DateTime> get updated=>Map.unmodifiable(_updated);
  int get estimatedBytes {
    try{return utf8.encode(jsonEncode(_records,toEncodable:(value)=>value.toString())).length;}
    catch(_){return 0;}
  }
  bool get verified=>_uid!=null&&_uid==FirebaseAuth.instance.currentUser?.uid;
  void clear(){
    _generation++;
    for(final subscription in _subscriptions){unawaited(subscription.cancel());}
    _subscriptions.clear();
    _records.clear();_errors.clear();_updated.clear();
    _uid=null;_scope=null;
    notifyListeners();
  }
  void endSession(){
    _requestedScope=null;_requestedUid=null;_requestedQueries={};
    clear();
  }
  void setEnabled(bool value){
    _enabled=value;
    if(!value){clear();return;}
    restart();
  }
  void restart(){
    final scope=_requestedScope,uid=_requestedUid;
    if(scope==null||uid==null){notifyListeners();return;}
    clear();
    start(scope,uid,_requestedQueries);
  }
  void start(String scope,String uid,Map<String,Query<Map<String,dynamic>>> queries){
    if(FirebaseAuth.instance.currentUser?.uid!=uid)return;
    _requestedScope=scope;_requestedUid=uid;_requestedQueries=Map.of(queries);
    if(!_enabled)return;
    if(_scope==scope)return;
    clear();_scope=scope;_uid=uid;
    final generation=_generation;
    for(final entry in queries.entries){
      final key=entry.key;
      final subscription=entry.value.snapshots(includeMetadataChanges:true).listen((snapshot){
        if(generation!=_generation||!verified)return;
        if(snapshot.metadata.isFromCache||snapshot.metadata.hasPendingWrites)return;
        // Reconcile by document identity including removals and any records
        // omitted from earlier cache-only or pending-write snapshots.
        final rows=_records.putIfAbsent(key,()=>{});
        final liveIds=snapshot.docs.map((d)=>d.id).toSet();
        rows.removeWhere((id,_)=>!liveIds.contains(id));
        for(final doc in snapshot.docs){rows[doc.id]=doc.data();}
        _updated[key]=DateTime.now();_errors.remove(key);notifyListeners();
      },onError:(Object error){
        if(generation!=_generation)return;
        _records.remove(key);_updated.remove(key);
        _errors[key]='Server access unavailable';notifyListeners();
      });
      _subscriptions.add(subscription);
    }
    notifyListeners();
  }
}
