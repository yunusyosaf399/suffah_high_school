import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'school_downloads.dart';

/// Explicit scalar/tagged encoding of chat fields, including file bytes and
/// timestamps. No Firestore SDK document objects are serialized.
Object? encodeChatValue(Object? v){
  if(v is Timestamp)return {'@timestamp':[v.seconds,v.nanoseconds]};
  if(v is Blob)return {'@blob':base64Encode(v.bytes)};
  if(v is Map)return {for(final e in v.entries)if(e.key is String)e.key as String:encodeChatValue(e.value)};
  if(v is List)return v.map(encodeChatValue).toList();
  if(v==null||v is String||v is bool||v is num&&v.isFinite)return v;
  return null;
}
Object? decodeChatValue(Object? v){
  if(v is Map){
    if(v.length==1&&v['@timestamp'] is List){
      final t=v['@timestamp'] as List;
      return Timestamp(t[0] as int,t[1] as int);
    }
    if(v.length==1&&v['@blob'] is String)return Blob(base64Decode(v['@blob'] as String));
    return {for(final e in v.entries)e.key.toString():decodeChatValue(e.value)};
  }
  if(v is List)return v.map(decodeChatValue).toList();
  return v;
}
class LocalChatMessage{
  const LocalChatMessage(this.id,this.data,{this.pending=false});
  final String id;
  final Map<String,dynamic> data;
  final bool pending;
  factory LocalChatMessage.fromSnapshot(QueryDocumentSnapshot<Map<String,dynamic>> d)=>
    LocalChatMessage(d.id,d.data(),pending:d.metadata.hasPendingWrites);
  factory LocalChatMessage.fromMap(Map row)=>LocalChatMessage(row['id'] as String,
    Map<String,dynamic>.from(decodeChatValue(row['data']) as Map));
  Map<String,dynamic> toMap()=>{'id':id,'data':encodeChatValue(data)};
}
/// Only already downloaded, authorized messages are saved. No full-history
/// background scan; older pages are loaded on demand, with an explicit cap.
class ChatHistoryCache{
  static const maxMessages=300;
  static String key(String thread)=>'history/$thread';
  static Future<List<LocalChatMessage>> read(String uid,String thread)async{
    final store=SchoolDownloads.instance;
    await store.waitChatStorage();
    final data=await store.readChatLocal(uid,key(thread));
    try{return (data?['rows'] as List? ?? []).map((r)=>LocalChatMessage.fromMap(r as Map)).toList();}
    catch(_){return [];}
  }
  static Future<void> save(String uid,String thread,List<LocalChatMessage> rows)async{
    final projected=<Map<String,dynamic>>[];
    var bytes=0;
    for(final row in rows.take(maxMessages)){
      if(row.pending)continue;
      final encoded=row.toMap(),size=utf8.encode(jsonEncode(encoded)).length;
      if(bytes+size>4*1024*1024)break;
      projected.add(encoded);bytes+=size;
    }
    await SchoolDownloads.instance.saveChatLocal(uid,key(thread),{'rows':projected},DateTime.now().add(const Duration(days:7)));
  }
  static Future<void> clear(String uid,String? thread)=>SchoolDownloads.instance.removeChatLocal(uid,thread==null?'history/':key(thread),prefix:thread==null);
}

/// Shared durable receipt ledger. Success is recorded only after the actual
/// transaction succeeds; a failed network attempt never becomes delivered.
/// Higher-level acknowledgments (read/played) are not suppressed by delivery.
class ChatReceiptCache{
  ChatReceiptCache._();
  static final shared=ChatReceiptCache._();
  static const _name='receipts-v1';
  final _done=<String,int>{};
  final _pending=<String,int>{};
  final _inFlight=<String,Future<void>>{};
  final _retryAfter=<String,DateTime>{};
  String? _account;
  int _epoch=0;
  Future<void>? _ready;
  void clear(){_epoch++;_account=null;_done.clear();_pending.clear();_inFlight.clear();_retryAfter.clear();_ready=null;}
  Future<void> _prepare(String account)async{
    if(_account!=account){clear();_account=account;}
    final epoch=_epoch;
    _ready??=()async{
      final store=SchoolDownloads.instance;
      await store.waitChatStorage();
      final saved=await store.readChatLocal(account,_name);
      if(_epoch!=epoch||_account!=account)return;
      for(final pair in (saved?['done'] as Map? ?? {}).entries){
        if(pair.key is String&&pair.value is int)_done[pair.key as String]=pair.value as int;
      }
      for(final pair in (saved?['pending'] as Map? ?? {}).entries){
        if(pair.key is String&&pair.value is int)_pending[pair.key as String]=pair.value as int;
      }
    }();
    await _ready;
  }
  Future<void> _save(String account)async{
    while(_done.length>1200)_done.remove(_done.keys.first);
    while(_pending.length>200)_pending.remove(_pending.keys.first);
    await SchoolDownloads.instance.saveChatLocal(account,_name,{'done':Map.of(_done),'pending':Map.of(_pending)},
      DateTime.now().add(const Duration(days:7)),server:false);
  }
  Future<void> run(String account,String thread,String id,int level,Future<void> Function(int) commit)async{
    await _prepare(account);
    if(_account!=account||FirebaseAuth.instance.currentUser?.uid!=account)return;
    final epoch=_epoch,key='$thread/$id';
    if((_done[key]??0)>=level)return;
    if(_retryAfter[key]?.isAfter(DateTime.now())==true){
      if(level>1){_pending[key]=level;await _save(account);}
      return;
    }
    final existing=_inFlight[key];
    if(existing!=null){
      await existing;
      if(_epoch==epoch&&(_done[key]??0)<level)await run(account,thread,id,level,commit);
      return;
    }
    if(level>1){_pending[key]=level;await _save(account);}
    if(_epoch!=epoch||_account!=account)return;
    // Recheck after the disk write, since another caller may have entered.
    if(_inFlight.containsKey(key)){await run(account,thread,id,level,commit);return;}
    final work=()async{
      try{
        await commit(level);
        if(_epoch!=epoch||_account!=account)return;
        _done.remove(key);_done[key]=level;
        if((_pending[key]??0)<=level)_pending.remove(key);
        _retryAfter.remove(key);
        await _save(account);
      }catch(e){
        if(_epoch==epoch){
          _retryAfter[key]=DateTime.now().add(Duration(minutes:e is FirebaseException&&e.code=='resource-exhausted'?15:1));
          if(e is FirebaseException&&['permission-denied','unauthenticated','not-found'].contains(e.code)){
            _pending.remove(key);await _save(account);
          }
        }
        rethrow;
      }
    }();
    _inFlight[key]=work;
    try{await work;}finally{if(identical(_inFlight[key],work))_inFlight.remove(key);}
  }
  Future<void> flush(String account,String thread,Future<void> Function(String,int) commit)async{
    await _prepare(account);
    if(_account!=account)return;
    for(final entry in _pending.entries.where((e)=>e.key.startsWith('$thread/')).take(10).toList()){
      final id=entry.key.substring(thread.length+1);
      try{await run(account,thread,id,entry.value,(level)=>commit(id,level));}catch(_){}
    }
  }
}
