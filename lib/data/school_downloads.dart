import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cryptography/cryptography.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

const schoolDownloadValidity=Duration(days:7);
const schoolDownloadLimit=1000;
const _maxBytes=2*1024*1024;

/// Only fields needed for a read-only register are stored. No full profiles,
/// contact information, private notes, document contents or credentials.
List<String> schoolDownloadFields(String category){
  if(category=='Classes')return const ['name','section','active'];
  if(category=='Students')return const ['admissionNo','fullName','classId','rollNo','status','active'];
  if(category=='Staff')return const ['staffNo','fullName','roleType','designation','active'];
  if(category.startsWith('Fee bills')||category.contains('salary bills')||category=='Salary bills') {
    return const ['title','studentName','staffName','className','month','amountMinor','paidMinor','category','status'];
  }
  if(category=='Examinations'||category=='My examinations') {
    return const ['title','name','className','classId','subject','kind','examDate','maxMarks','resultStatus','active'];
  }
  if(category=='Classwork'||category=='My classwork') {
    return const ['title','className','classId','subject','kind','dueDate','active'];
  }
  if(category.startsWith('Attendance · '))return const ['date','status','classId'];
  return const [];
}

Map<String,dynamic> projectSchoolDownloadRow(String category,String id,Map<String,dynamic> data){
  final row=<String,dynamic>{'id':id};
  for(final field in schoolDownloadFields(category)){
    final value=data[field];
    if(value is String||value is bool||(value is num&&value.isFinite)){
      row[field]=value;
    }else if(value is Timestamp){
      row[field]=value.toDate().toIso8601String();
    }
  }
  return row;
}

bool schoolDownloadFresh(Object? savedAt,DateTime now){
  if(savedAt is! int)return false;
  final age=now.millisecondsSinceEpoch-savedAt;
  return age>=0&&age<=schoolDownloadValidity.inMilliseconds;
}

class DownloadedSchoolCategory {
  const DownloadedSchoolCategory({required this.rows,required this.savedAt,required this.truncated});
  final List<Map<String,dynamic>> rows;
  final DateTime savedAt;
  final bool truncated;
}

/// Storage adapter. Android uses the existing Android Keystore/AtomicFile
/// encrypted store; Windows uses user-bound DPAPI and app-support files.
/// No plaintext fallback. The general cache never contains outbox jobs.
class _SchoolDownloadDisk {
  static const _android=MethodChannel('suffah/attendance_offline');
  static const _windows=MethodChannel('suffah/school_cache_crypto');
  static bool get supported=>!kIsWeb&&
      (defaultTargetPlatform==TargetPlatform.android||defaultTargetPlatform==TargetPlatform.windows);
  static bool get _isAndroid=>defaultTargetPlatform==TargetPlatform.android;
  static final _valid=RegExp(r'^[A-Za-z0-9_-]{1,128}$');
  static void _check(String uid){
    if(!_valid.hasMatch(uid))throw StateError('Invalid cache account.');
  }
  static Future<String> key(String category)async{
    final hash=await Sha256().hash(utf8.encode(category));
    return 'cache_sync_'+hash.bytes.map((b)=>b.toRadixString(16).padLeft(2,'0')).join();
  }
  static Future<Directory> _root(String uid)async{
    _check(uid);
    final root=await getApplicationSupportDirectory();
    return Directory('${root.path}/school-downloads-v1/$uid');
  }
  static Future<File> _file(String uid,String key)async{
    if(!_valid.hasMatch(key)||!key.startsWith('cache_sync_'))throw StateError('Invalid cache key.');
    return File('${(await _root(uid)).path}/$key.bin');
  }
  static String _context(String uid,String key)=>'suffah/downloads/v1/$uid/$key';
  static Future<Map<String,dynamic>?> read(String uid,String key)async{
    _check(uid);
    if(!supported)return null;
    final String? raw;
    if(_isAndroid){
      raw=await _android.invokeMethod<String>('read',{'uid':uid,'name':key});
    }else{
      final file=await _file(uid,key);
      if(!await file.exists())return null;
      if(await file.length()>_maxBytes+65536)throw StateError('Encrypted cache exceeds limit.');
      final bytes=await _windows.invokeMethod<Uint8List>('unprotect',{
        'bytes':await file.readAsBytes(),'context':_context(uid,key),
      });
      if(bytes==null)throw StateError('Cache decryption unavailable.');
      raw=utf8.decode(bytes);
    }
    if(raw==null)return null;
    if(utf8.encode(raw).length>_maxBytes)throw StateError('Cache exceeds limit.');
    return Map<String,dynamic>.from(jsonDecode(raw) as Map);
  }
  static Future<void> write(String uid,String key,Map<String,dynamic> value)async{
    _check(uid);
    if(!supported)return;
    final bytes=Uint8List.fromList(utf8.encode(jsonEncode(value)));
    if(bytes.length>_maxBytes)throw StateError('Download exceeds cache size limit.');
    if(_isAndroid){
      await _android.invokeMethod<bool>('write',{'uid':uid,'name':key,'data':utf8.decode(bytes)});
      return;
    }
    final protected=await _windows.invokeMethod<Uint8List>('protect',{
      'bytes':bytes,'context':_context(uid,key),
    });
    if(protected==null)throw StateError('Cache encryption unavailable.');
    final file=await _file(uid,key);
    await file.parent.create(recursive:true);
    final temp=File('${file.path}.part');
    try{
      await temp.writeAsBytes(protected,flush:true);
      await temp.rename(file.path);
    }finally{if(await temp.exists())await temp.delete();}
  }
  static Future<void> remove(String uid,String key)async{
    if(!supported)return;
    if(_isAndroid){
      await _android.invokeMethod<bool>('removeSchoolDownload',{'uid':uid,'name':key});
    }else{
      final file=await _file(uid,key);
      if(await file.exists())await file.delete();
    }
  }
  static Future<void> clear(String uid)async{
    _check(uid);
    if(!supported)return;
    if(_isAndroid){
      await _android.invokeMethod<bool>('clearSchoolDownloads',{'uid':uid});
    }else{
      final root=await _root(uid);
      if(await root.exists())await root.delete(recursive:true);
    }
  }
  static Future<int> bytes(String uid)async{
    if(!supported)return 0;
    if(_isAndroid)return (await _android.invokeMethod<int>('schoolDownloadBytes',{'uid':uid}))??0;
    final root=await _root(uid);
    if(!await root.exists())return 0;
    var total=0;
    await for(final file in root.list(followLinks:false)){
      if(file is File)total+=await file.length();
    }
    return total;
  }
}

/// Role-scoped persistent *read-only* workspace. It does not hand disk data
/// to the transaction, result publishing, payroll or editable record APIs.
/// A cached user profile may reopen a matching previously verified lease;
/// neither the profile nor an SDK cache snapshot can create a new lease.
class SchoolDownloads extends ChangeNotifier {
  SchoolDownloads._();
  static final instance=SchoolDownloads._();
  String? _uid,_scope;
  bool _verified=false;
  bool _lease=false;
  bool _paused=false;
  int _epoch=0;
  int _bytes=0;
  Set<String> _categories={};
  final _data=<String,DownloadedSchoolCategory>{};
  final _errors=<String,String>{};
  Future<void> _tail=Future<void>.value();
  static const _manifest='cache_sync_manifest';
  bool get supported=>_SchoolDownloadDisk.supported;
  bool get serverVerified=>_verified;
  bool get paused=>_paused;
  int get diskBytes=>_bytes;
  List<String> get categories=>List.unmodifiable(_categories);
  Map<String,String> get errors=>Map.unmodifiable(_errors);
  bool get _currentAccount=>_uid!=null&&FirebaseAuth.instance.currentUser?.uid==_uid;
  DownloadedSchoolCategory? category(String key){
    if(!_currentAccount||!_lease||_paused||!_categories.contains(key))return null;
    final value=_data[key];
    return value!=null&&schoolDownloadFresh(value.savedAt.millisecondsSinceEpoch,DateTime.now())?value:null;
  }
  bool _current(int epoch,String uid)=>epoch==_epoch&&_uid==uid&&_currentAccount&&!_paused;
  void _queue(Future<void> Function() task){
    _tail=_tail.then((_)=>task()).catchError((Object error){
      debugPrint('School download storage operation failed: ${error.runtimeType}');
    });
  }
  void activate(String uid,String scope,Iterable<String> categories,{required bool verified}){
    if(!supported||FirebaseAuth.instance.currentUser?.uid!=uid)return;
    final next=categories.where((key)=>schoolDownloadFields(key).isNotEmpty).toSet();
    if(_uid==uid&&_scope==scope&&_verified==verified&&setEquals(next,_categories))return;
    final oldUid=_uid;
    final changed=_uid!=uid||_scope!=scope||!setEquals(next,_categories);
    _uid=uid;_scope=scope;_verified=verified;_categories=next;
    if(changed){
      _data.clear();_errors.clear();_bytes=0;_lease=false;_paused=false;
    }
    final epoch=++_epoch;
    notifyListeners();
    _queue(()async{
      if(oldUid!=null&&oldUid!=uid)await _SchoolDownloadDisk.clear(oldUid);
      if(!_current(epoch,uid))return;
      try{
        final manifest=await _SchoolDownloadDisk.read(uid,_manifest);
        if(!_current(epoch,uid))return;
        final matches=manifest?['scope']==scope&&
            schoolDownloadFresh(manifest?['verifiedAt'],DateTime.now());
        if(!matches){
          _lease=false;_data.clear();
          if(!verified){_bytes=await _SchoolDownloadDisk.bytes(uid);if(_current(epoch,uid))notifyListeners();return;}
          await _SchoolDownloadDisk.clear(uid);
        }
        if(!_current(epoch,uid))return;
        if(verified){
          await _SchoolDownloadDisk.write(uid,_manifest,{
            'scope':scope,'verifiedAt':DateTime.now().millisecondsSinceEpoch,
          });
        }
        if(!_current(epoch,uid))return;
        _lease=true;
        for(final key in next){
          if(!_current(epoch,uid))return;
          try{
            final raw=await _SchoolDownloadDisk.read(uid,await _SchoolDownloadDisk.key(key));
            if(!_current(epoch,uid))return;
            if(raw?['scope']!=scope||raw?['category']!=key||
                !schoolDownloadFresh(raw?['savedAt'],DateTime.now()))continue;
            final rows=raw!['rows'] as List;
            if(rows.length>schoolDownloadLimit)throw StateError('Invalid cached row count.');
            _data[key]=DownloadedSchoolCategory(
              rows:List.unmodifiable(rows.map((row)=>Map<String,dynamic>.unmodifiable(
                Map<String,dynamic>.from(row as Map)))),
              savedAt:DateTime.fromMillisecondsSinceEpoch(raw['savedAt'] as int),
              truncated:raw['truncated']==true,
            );
          }catch(_){if(_current(epoch,uid))_errors[key]='Downloaded records unavailable';}
        }
        final size=await _SchoolDownloadDisk.bytes(uid);
        if(_current(epoch,uid)){_bytes=size;notifyListeners();}
      }catch(_){
        if(_current(epoch,uid)){
          _lease=false;_data.clear();_errors['Storage']='Encrypted local storage unavailable';notifyListeners();
        }
      }
    });
  }
  /// Called exclusively for a complete server-confirmed snapshot.
  void record(String key,Iterable<QueryDocumentSnapshot<Map<String,dynamic>>> docs){
    if(!supported||!_currentAccount||!_verified||_paused||!_categories.contains(key))return;
    final uid=_uid!,scope=_scope!,epoch=_epoch;
    final now=DateTime.now();
    final rows=[for(final doc in docs.take(schoolDownloadLimit))
      projectSchoolDownloadRow(key,doc.id,doc.data())];
    final truncated=docs.length>=schoolDownloadLimit;
    _queue(()async{
      if(!_current(epoch,uid)||!_verified||!_lease)return;
      try{
        final raw={'scope':scope,'category':key,'savedAt':now.millisecondsSinceEpoch,
          'truncated':truncated,'rows':rows};
        await _SchoolDownloadDisk.write(uid,await _SchoolDownloadDisk.key(key),raw);
        final size=await _SchoolDownloadDisk.bytes(uid);
        if(!_current(epoch,uid))return;
        _data[key]=DownloadedSchoolCategory(rows:List.unmodifiable(rows.map(Map<String,dynamic>.unmodifiable)),
          savedAt:now,truncated:truncated);
        _errors.remove(key);_bytes=size;notifyListeners();
      }catch(_){if(_current(epoch,uid)){_errors[key]='Could not save encrypted download';notifyListeners();}}
    });
  }
  void invalidate(String key){
    if(!_currentAccount||!_categories.contains(key))return;
    final uid=_uid!,epoch=_epoch;
    _data.remove(key);_errors[key]='Server access unavailable';notifyListeners();
    _queue(()async{
      if(!_current(epoch,uid))return;
      await _SchoolDownloadDisk.remove(uid,await _SchoolDownloadDisk.key(key));
      final size=await _SchoolDownloadDisk.bytes(uid);
      if(_current(epoch,uid)){_data.remove(key);_bytes=size;notifyListeners();}
    });
  }
  /// Clear only general downloads; the teacher's durable outbox is untouched.
  void clearAndPause(){
    final uid=_uid;
    ++_epoch;_paused=true;_lease=false;_data.clear();_errors.clear();_bytes=0;notifyListeners();
    if(uid!=null)_queue(()=>_SchoolDownloadDisk.clear(uid));
  }
  void resume(){
    if(!_paused)return;
    final uid=_uid,scope=_scope,verified=_verified,keys=Set<String>.of(_categories);
    _paused=false;
    if(uid==null||scope==null){notifyListeners();return;}
    _scope=null;
    activate(uid,scope,keys,verified:verified);
  }
  /// Logout/revocation clears local copies. Widget disposal does not erase
  /// encrypted downloads, allowing an ordinary restart to restore them.
  void end({required bool purge}){
    final uid=_uid;
    ++_epoch;_uid=null;_scope=null;_verified=false;_lease=false;_paused=false;
    _categories={};_data.clear();_errors.clear();_bytes=0;notifyListeners();
    if(purge&&uid!=null)_queue(()=>_SchoolDownloadDisk.clear(uid));
  }
}
