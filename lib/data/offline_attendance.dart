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
  static Future<void> write(String name,Map<String,dynamic> data,{String? expectedUid})async{
    if(!supported)return;
    final account=uid;
    if(expectedUid!=null&&account!=expectedUid)throw StateError('School account changed.');
    await _channel.invokeMethod<bool>('write',{'uid':account,'name':'cache_'+name,'data':jsonEncode({...data,'savedAt':DateTime.now().millisecondsSinceEpoch})});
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
  /// Persist only the safe roster projection, shared by attendance and marks.
  static Future<void> downloadRoster(String classId,{required String accountUid})async{
    if(!supported||uid!=accountUid||classId.isEmpty||classId.contains('/'))return;
    final roster=await FirebaseFirestore.instance.collection('class_rosters').doc(classId)
      .collection('students').where('active',isEqualTo:true).limit(1001)
      .get(const GetOptions(source:Source.server)).timeout(const Duration(seconds:15));
    if(roster.docs.length>1000)throw StateError('Class roster exceeds the offline limit.');
    await write('roster_'+classId,{'rows':[
      for(final doc in roster.docs)
        {'id':doc.id,'name':doc.data()['fullName']??'','rollNo':doc.data()['rollNo']??'',
         'classId':classId,'guardianName':doc.data()['guardianName']??''}
    ]},expectedUid:accountUid);
  }

  /// Prefetch all permitted classes after verified sign-in; attendance
  /// assignment and subject assignments are independent.
  static Future<void> prepare(String staffId,{required String accountUid,
      bool attendance=true,bool academics=false,bool classwork=false})async{
    if(!supported||uid!=accountUid||staffId.isEmpty)return;
    final db=FirebaseFirestore.instance;
    const server=GetOptions(source:Source.server);
    final classIds=<String>{};
    String? attendanceClass;
    if(attendance){
      try{
        final link=(await db.collection('attendance_teacher_links').doc(staffId).get(server)
          .timeout(const Duration(seconds:15))).data();
        final valid=link!=null&&link['active']==true&&link['staffId']==staffId;
        await write('assignment_'+staffId,{
          'active':valid,'staffId':staffId,
          'classId':link?['classId']??'','className':link?['className']??'','staffName':link?['staffName']??'',
        },expectedUid:accountUid);
        final id=link?['classId'];
        if(valid&&id is String&&id.isNotEmpty&&!id.contains('/')){
          classIds.add(id);attendanceClass=id;
        }
      }catch(error){debugPrint('Attendance assignment download unavailable: ${error.runtimeType}');}
    }
    if(academics||classwork){
      try{
        final assignments=await db.collection('teacher_assignments')
          .where('staffId',isEqualTo:staffId).limit(1001).get(server)
          .timeout(const Duration(seconds:15));
        if(assignments.docs.length>1000)throw StateError('Too many teaching assignments.');
        for(final doc in assignments.docs){
          final data=doc.data(),id=doc.data()['classId'];
          if(data['active']==true&&id is String&&id.isNotEmpty&&!id.contains('/'))classIds.add(id);
        }
      }catch(error){debugPrint('Teaching assignment download unavailable: ${error.runtimeType}');}
    }
    for(final id in classIds){
      if(uid!=accountUid)return;
      try{await downloadRoster(id,accountUid:accountUid);}
      catch(error){debugPrint('Offline roster download unavailable: ${error.runtimeType}');}
    }
    if(attendanceClass!=null){
      final classId=attendanceClass;
      final now=DateTime.now();
      for(var offset=0;offset<7;offset++){
        if(uid!=accountUid)return;
        final day=DateTime(now.year,now.month,now.day-offset);
        final key='${day.year.toString().padLeft(4,'0')}-${day.month.toString().padLeft(2,'0')}-${day.day.toString().padLeft(2,'0')}';
        final id=classId+'_'+key.replaceAll('-','');
        try{
          final snapshot=await db.collection('attendance_days').doc(id).collection('marks')
            .where('classId',isEqualTo:classId).get(server).timeout(const Duration(seconds:8));
          await write('marks_'+id,{'marks':{for(final doc in snapshot.docs)
            if(doc.data()['status'] is String)doc.id:doc.data()['status']}},expectedUid:accountUid);
        }catch(error){debugPrint('Attendance history download unavailable: ${error.runtimeType}');}
      }
    }
  }
  static Future<void> clearReadCache(String accountUid)async{
    if(supported)await _channel.invokeMethod<bool>('clearReadCache',{'uid':accountUid});
  }
  static Future<void> resume()async{
    if(supported&&FirebaseAuth.instance.currentUser!=null){
      await _channel.invokeMethod<bool>('resume',{'uid':uid});
    }
  }
}
