import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../data/offline_attendance.dart';
import '../data/offline_upload_diagnostics.dart';

String schoolCacheSize(int bytes){
  if(bytes<1024)return '$bytes B';
  if(bytes<1048576)return '${(bytes/1024).toStringAsFixed(1)} KB';
  return '${(bytes/1048576).toStringAsFixed(2)} MB';
}
String? _account(){
  try{return FirebaseAuth.instance.currentUser?.uid;}catch(_){return null;}
}
Future<OfflineUploadReport> _readReport(String uid)async{
  if(_account()!=uid)throw StateError('Account changed.');
  final jobs=await OfflineAttendance.uploadDiagnostics();
  final usage=await OfflineAttendance.storageUsage();
  if(_account()!=uid)throw StateError('Account changed.');
  return OfflineUploadReport(jobs,usage);
}

/// A measured Android-only storage summary. It never schedules uploads.
class SchoolUploadStorageTile extends StatefulWidget {
  const SchoolUploadStorageTile({super.key});
  @override State<SchoolUploadStorageTile> createState()=>_SchoolUploadStorageTileState();
}
class _SchoolUploadStorageTileState extends State<SchoolUploadStorageTile>{
  late final _uid=_account();
  late Future<OfflineUploadReport> _report=_readReport(_uid!);
  @override Widget build(BuildContext context){
    if(!OfflineAttendance.supported||_uid==null||_account()!=_uid)return const SizedBox.shrink();
    return FutureBuilder<OfflineUploadReport>(future:_report,builder:(context,snapshot){
      final report=snapshot.data;
      return ListTile(leading:const Icon(Icons.cloud_upload_outlined),
        title:const Text('Teacher offline storage & uploads'),
        subtitle:Text(snapshot.hasError?'Unable to read local storage. Open diagnostics to retry.':
          report==null?'Reading encrypted files…':
          'Teacher cache: ${schoolCacheSize(report.teacherCacheBytes)} · Queue: ${schoolCacheSize(report.outboxBytes)}\n'
          '${report.pendingEntries} queued · ${report.blockedEntries} need review${report.unreadableJobs>0?' · ${report.unreadableJobs} unreadable job(s)':''}'),
        trailing:const Icon(Icons.chevron_right),onTap:()async{
          await Navigator.push<void>(context,MaterialPageRoute(builder:(_)=>const SchoolUploadQueuePage()));
          if(mounted&&_account()==_uid)setState(()=>_report=_readReport(_uid!));
        });
    });
  }
}

class SchoolUploadQueuePage extends StatefulWidget {
  const SchoolUploadQueuePage({super.key});
  @override State<SchoolUploadQueuePage> createState()=>_SchoolUploadQueuePageState();
}
class _SchoolUploadQueuePageState extends State<SchoolUploadQueuePage>{
  late final String? _uid;
  OfflineUploadReport? _report;
  Timer? _timer;
  StreamSubscription<User?>? _auth;
  bool _loading=false,_acting=false;
  String? _error;
  String _filter='all';
  bool get _sameAccount=>_uid!=null&&_account()==_uid;
  @override void initState(){
    super.initState();
    _uid=_account();
    _refresh();
    if(_uid!=null){
      _auth=FirebaseAuth.instance.authStateChanges().listen((user){
        if(mounted&&user?.uid!=_uid)setState((){_report=null;_error='School account changed.';});
      });
      _timer=Timer.periodic(const Duration(seconds:8),(_){
        if(mounted&&ModalRoute.of(context)?.isCurrent==true&&!_acting)_refresh();
      });
    }
  }
  @override void dispose(){_timer?.cancel();_auth?.cancel();super.dispose();}
  Future<void> _refresh()async{
    if(!mounted||!_sameAccount||_loading||!OfflineAttendance.supported)return;
    setState((){_loading=true;});
    try{
      final report=await _readReport(_uid!);
      if(mounted&&_sameAccount)setState((){_report=report;_error=null;});
    }catch(_){
      if(mounted)setState((){_report=null;_error='Unable to inspect encrypted uploads. Keep the existing app data.';});
    }finally{
      if(mounted)setState(()=>_loading=false);
    }
  }
  Future<void> _resume()async{
    if(!_sameAccount||_acting)return;
    setState(()=>_acting=true);
    try{
      await OfflineAttendance.resume();
      if(mounted&&_sameAccount)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content:Text('Pending jobs have been scheduled. Uploads require server authorization and connectivity.')));
    }catch(_){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Could not schedule pending jobs. Records were retained.')));
    }finally{if(mounted){setState(()=>_acting=false);await _refresh();}}
  }
  Future<void> _retry(OfflineUploadJob job)async{
    if(!_sameAccount||_acting||!job.retryable)return;
    final confirm=await showDialog<bool>(context:context,builder:(dialog)=>AlertDialog(
      title:const Text('Retry rejected upload?'),
      content:const Text('Use this after the school corrects server permissions. The same saved entries will be checked again. Existing conflicting marks will not be overwritten.'),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(dialog,false),child:const Text('Cancel')),
        FilledButton(onPressed:()=>Navigator.pop(dialog,true),child:const Text('Retry')),
      ]));
    if(confirm!=true||!mounted||!_sameAccount)return;
    setState(()=>_acting=true);
    try{
      final count=await OfflineAttendance.retryUpload(job.id);
      if(mounted&&_sameAccount)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(
        count==0?'The job is no longer eligible for retry.':'$count entries scheduled for retry. Server confirmation is still required.')));
    }catch(_){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Could not schedule this job. Refresh to check the retained records.')));
    }finally{if(mounted){setState(()=>_acting=false);await _refresh();}}
  }
  Future<void> _details(OfflineUploadJob job)async{
    if(!_sameAccount)return;
    final entries=job.entries.entries.toList()..sort((a,b)=>a.key.compareTo(b.key));
    await showDialog<void>(context:context,builder:(dialog)=>AlertDialog(
      title:Text(job.label),
      content:SizedBox(width:460,height:400,child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        if(job.classId.isNotEmpty)Text('Class: ${job.classId}'),
        if(job.date.isNotEmpty)Text('Date: ${job.date}'),
        if(job.assessmentId.isNotEmpty)Text('Assessment: ${job.assessmentId}'),
        if(job.reason.isNotEmpty)Padding(padding:const EdgeInsets.symmetric(vertical:8),child:Text(job.reason)),
        const Text('Saved proposed values only. These are not verified server values. Review conflicting records with the school.'),
        const Divider(),
        Expanded(child:entries.isEmpty?const Center(child:Text('No readable entries in this job.')):
          ListView.builder(itemCount:entries.length,itemBuilder:(context,index){
            final e=entries[index];
            return ListTile(dense:true,title:Text(e.key),
              subtitle:Text(job.maximum==null?'Saved: ${e.value}':'Saved: ${e.value} / ${job.maximum}'));
          })),
      ])),
      actions:[TextButton(onPressed:()=>Navigator.pop(dialog),child:const Text('Close'))]));
    if(mounted)await _refresh();
  }
  @override Widget build(BuildContext context){
    final report=_sameAccount?_report:null;
    final jobs=(report?.jobs??const <OfflineUploadJob>[]).where((job)=>
      _filter=='all'||(_filter=='review'&&!job.pending)||(_filter=='pending'&&job.pending)).toList()
      ..sort((a,b)=>(b.createdAt?.millisecondsSinceEpoch??0).compareTo(a.createdAt?.millisecondsSinceEpoch??0));
    return Scaffold(appBar:AppBar(title:const Text('Offline upload queue'),actions:[
      IconButton(tooltip:'Refresh upload diagnostics',onPressed:_loading||_acting?null:_refresh,icon:const Icon(Icons.refresh)),
    ]),body:SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:840),
      child:ListView(padding:const EdgeInsets.all(14),children:[
        if(!_sameAccount||!OfflineAttendance.supported)
          const Text('The current account has no accessible Android offline queue.')
        else...[
          if(_loading||_acting)const LinearProgressIndicator(),
          if(_error!=null)Text(_error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
          if(report!=null)...[
            Card(child:Column(children:[
              ListTile(leading:const Icon(Icons.cloud_upload_outlined),title:Text('${report.pendingEntries} entries queued'),
                subtitle:const Text('Waiting for connectivity or being processed.')),
              ListTile(leading:const Icon(Icons.warning_amber_outlined),title:Text('${report.blockedEntries} entries need review'),
                subtitle:Text('${report.retryableJobs} rejected job(s) eligible for manual retry.')),
              if(report.unreadableJobs>0)ListTile(leading:const Icon(Icons.error_outline),
                title:Text('${report.unreadableJobs} unreadable or unknown job(s)'),subtitle:const Text('Retained on this device. Contact support.')),
              ListTile(leading:const Icon(Icons.storage_outlined),title:const Text('Encrypted local files'),
                subtitle:Text('Teacher cache: ${schoolCacheSize(report.teacherCacheBytes)} · Outbox: ${schoolCacheSize(report.outboxBytes)}')),
              Padding(padding:const EdgeInsets.all(12),child:FilledButton.tonalIcon(
                onPressed:_acting||report.pendingEntries==0?null:_resume,
                icon:const Icon(Icons.sync),label:const Text('Resume pending uploads'))),
            ])),
            const SizedBox(height:8),
            DropdownButtonFormField<String>(initialValue:_filter,isExpanded:true,
              decoration:const InputDecoration(labelText:'Show',border:OutlineInputBorder()),
              items:const [DropdownMenuItem(value:'all',child:Text('All jobs')),
                DropdownMenuItem(value:'pending',child:Text('Queued')),
                DropdownMenuItem(value:'review',child:Text('Needs review'))],
              onChanged:(v)=>setState(()=>_filter=v??'all')),
            const SizedBox(height:8),
            if(jobs.isEmpty)const ListTile(title:Text('No matching queued jobs')),
            for(final job in jobs)Card(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
              ListTile(leading:Icon(job.pending?Icons.schedule:Icons.warning_amber_outlined),
                title:Text('${job.label} · ${job.entries.length} entries'),
                subtitle:Text([job.pending?'Queued':job.blocked?'Needs review':'Unreadable / unknown',
                  if(job.classId.isNotEmpty)job.classId,if(job.date.isNotEmpty)job.date,
                  if(job.assessmentId.isNotEmpty)job.assessmentId,if(job.reason.isNotEmpty)job.reason].join(' · ')),
                onTap:()=>_details(job),trailing:const Icon(Icons.chevron_right)),
              if(job.retryable)Padding(padding:const EdgeInsets.fromLTRB(12,0,12,10),child:OutlinedButton.icon(
                onPressed:_acting?null:()=>_retry(job),icon:const Icon(Icons.refresh),label:const Text('Retry this upload'))),
            ])),
            const Padding(padding:EdgeInsets.all(8),child:Text('Counts describe remaining local entries, not distinct students. This page never deletes queued attendance or marks. Genuine conflicts must be reviewed through the school’s authorized correction workflow.')),
          ],
        ],
      ]),
    ))));
  }
}
