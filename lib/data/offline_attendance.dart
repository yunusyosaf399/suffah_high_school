import 'dart:async';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Android's native encrypted outbox survives ordinary app termination.
/// No credentials or student records are written to shared preferences.
class OfflineAttendance {
  static const _channel=MethodChannel('suffah/attendance_offline');
  static bool get supported=>!kIsWeb&&defaultTargetPlatform==TargetPlatform.android;
  static String get uid=>FirebaseAuth.instance.currentUser?.uid??(throw StateError('Sign in again.'));
  static bool networkError(Object e)=>e is TimeoutException||
    e is FirebaseException&&['unavailable','deadline-exceeded','network-request-failed'].contains(e.code);
  static Future<Map<String,dynamic>?> read(String name)async{
    if(!supported)return null;
    final account=uid;
    final raw=await _channel.invokeMethod<String>('read',{'uid':account,'name':'cache_'+name});
    if(uid!=account)throw StateError('School account changed.');
    if(raw==null)return null;
    final data=Map<String,dynamic>.from(jsonDecode(raw) as Map);
    final saved=data['savedAt'];
    if(saved is! int||DateTime.now().millisecondsSinceEpoch-saved>const Duration(days:7).inMilliseconds)return null;
    return data;
  }
  static Future<void> write(String name,Map<String,dynamic> data)async{
    if(!supported)return;
    await _channel.invokeMethod<bool>('write',{'uid':uid,'name':'cache_'+name,'data':jsonEncode({...data,'savedAt':DateTime.now().millisecondsSinceEpoch})});
  }
  static Future<List<Map<String,dynamic>>> pending()async{
    if(!supported)return [];
    final account=uid;
    final raw=await _channel.invokeMethod<String>('pending',{'uid':account});
    if(uid!=account)throw StateError('School account changed.');
    return (jsonDecode(raw??'[]') as List).map((e)=>Map<String,dynamic>.from(e as Map)).toList();
  }
  static Future<void> enqueue(String classId,String date,Map<String,String> marks)async{
    if(!supported)throw UnsupportedError('Offline attendance is supported on Android.');
    await _channel.invokeMethod<String>('enqueue',{'uid':uid,'data':jsonEncode({'classId':classId,'date':date,'marks':marks})});
  }
  static Future<void> resume()async{
    if(supported&&FirebaseAuth.instance.currentUser!=null){
      await _channel.invokeMethod<bool>('resume',{'uid':uid});
    }
  }
}
