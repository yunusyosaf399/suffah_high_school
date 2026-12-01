import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../data/school_portal_client.dart';
import '../data/school_user_service.dart';
import '../data/school_admin_client.dart';
import 'school_data_admin_page.dart';

class DevelopmentAdminPage extends StatefulWidget {
  const DevelopmentAdminPage({super.key});
  @override
  State<DevelopmentAdminPage> createState()=>_DevelopmentAdminPageState();
}

class _DevelopmentAdminPageState extends State<DevelopmentAdminPage> {
  final _portal=SchoolAdminClient();
  List<String> _roots=[];
  String? _root;
  Future<void> _loadRoots()=>_run(()async{
    final result=await _portal.request('catalog');
    if(mounted)setState(()=>_roots=((result['collections'] as List? ?? []).whereType<String>().toList()..sort()));
  });
  bool _busy=false;
  bool _backup=false;
  String? _message;
  Map<String,dynamic>? _preview;
  String? get _uid=>FirebaseAuth.instance.currentUser?.uid;
  bool get _owner=>_uid==schoolOwnerUid;
  DocumentReference<Map<String,dynamic>> get _mode=>FirebaseFirestore.instance.collection('school_admin_control').doc('mode');

  Future<void> _run(Future<void> Function() work)async{
    if(_busy)return;
    setState((){_busy=true;_message=null;});
    try{await work();}
    catch(error){if(mounted)setState(()=>_message=error.toString());}
    finally{if(mounted)setState(()=>_busy=false);}
  }

  Future<bool> _confirm(String title,String message,String phrase)async{
    String typed='';
    return await showDialog<bool>(context:context,builder:(dialog)=>StatefulBuilder(
      builder:(context,change)=>AlertDialog(
        title:Text(title),content:Column(mainAxisSize:MainAxisSize.min,children:[
          Text(message),const SizedBox(height:12),Text('Type $phrase to continue.'),
          TextField(autocorrect:false,enableSuggestions:false,onChanged:(value)=>change(()=>typed=value),
            decoration:const InputDecoration(labelText:'Confirmation')),
        ]),actions:[
          TextButton(onPressed:()=>Navigator.pop(dialog,false),child:const Text('Cancel')),
          FilledButton(onPressed:typed==phrase?()=>Navigator.pop(dialog,true):null,child:const Text('Confirm')),
        ],
      ),
    ))==true;
  }

  Future<void> _setMode(String next)async{
    if(next=='production'){
      final ok=await _confirm('Activate production permanently?',
        'All IT administrators lose direct operational access and all development resets are blocked. Production IT access becomes read-only with approved corrections. This cannot be reversed in the app. Make sure testing is finished.',
        'ENABLE PRODUCTION');
      if(!ok||!mounted)return;
    }
    await _run(()async{
      await FirebaseFirestore.instance.runTransaction((tx)async{
        final current=(await tx.get(_mode)).data()?['mode'];
        if(current=='production'||(current!=null&&next!='production'))throw StateError('Production cannot be reopened.');
        tx.set(_mode,{'mode':next,'updatedBy':_uid,'updatedAt':FieldValue.serverTimestamp()});
      });
      if(mounted)setState((){_preview=null;_root=null;_backup=false;_message='Mode updated.';});
    });
  }

  Future<void> _loadPreview()=>_run(()async{
    final result=await _portal.request('developmentResetPreview',{'root':_root});
    if(mounted)setState((){_preview=result;_backup=false;});
  });

  Future<void> _delete()async{
    final id=_preview?['operationId'];
    if(id is! String||!_backup)return;
    final ok=await _confirm('Permanently delete previewed development records?',
      'This deletes up to 12 Firestore records from the selected categories. Only the exact previewed records are eligible. There is no undo. Continue only with a verified backup and no concurrent data entry.',
      'DELETE DEVELOPMENT DATA');
    if(!ok||!mounted)return;
    await _run(()async{
      final result=await _portal.request('developmentResetCommit',{
        'operationId':id,'confirmation':'DELETE DEVELOPMENT DATA','backupConfirmed':true,
      });
      if(mounted)setState((){
        _preview=null;_backup=false;
        _message='Deleted ${result['deletedCount']} records. Preview again to verify remaining records or process the next batch.';
      });
    });
  }

  @override
  Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:const Text('Development administration')),
    body:StreamBuilder<DocumentSnapshot<Map<String,dynamic>>>(
      stream:_mode.snapshots(includeMetadataChanges:true),
      builder:(context,mode){
        if(mode.hasError)return const Center(child:Text('Cannot verify school mode. Deploy the updated rules and retry.'));
        if(!mode.hasData||mode.data!.metadata.isFromCache||mode.data!.metadata.hasPendingWrites)
          return const Center(child:Text('Connecting to verify school mode…'));
        final current=mode.data!.data()?['mode'];
        final development=current=='development';
        final production=current=='production';
        return StreamBuilder<DocumentSnapshot<Map<String,dynamic>>>(
          stream:_uid==null?null:FirebaseFirestore.instance.collection('users').doc(_uid).snapshots(includeMetadataChanges:true),
          builder:(context,account){
            final user=account.data?.data();
            final active=account.hasData&&!account.hasError&&!account.data!.metadata.isFromCache&&
              user?['active']==true&&user?['removed']!=true;
            final granted=_owner||(active&&user?['role']=='it_admin'&&
              user?['permissions'] is Map&&(user?['permissions'] as Map)['it_reset']==true);
            final canReset=development&&active&&granted;
            final preview=_preview;
            return Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:820),
              child:ListView(padding:const EdgeInsets.all(16),children:[
                Card(child:ListTile(leading:Icon(production?Icons.lock:Icons.construction),
                  title:Text(production?'Production — bulk reset permanently locked':development?'Development mode':'Not configured — IT access disabled'),
                  subtitle:const Text('The owner controls school mode and individual IT account access.'))),
                if(_owner&&!production)...[
                  if(!development)FilledButton(onPressed:_busy?null:()=>_setMode('development'),child:const Text('Enable development mode')),
                  OutlinedButton(onPressed:_busy?null:()=>_setMode('production'),child:const Text('Enable production permanently')),
                ],
                if(_busy)const LinearProgressIndicator(),
                if(_message!=null)Padding(padding:const EdgeInsets.symmetric(vertical:12),child:Text(_message!)),
                if(!canReset)const Padding(padding:EdgeInsets.all(12),child:Text('Data reset is disabled. Development mode, an active account and explicit reset permission are required.')),
                if(canReset)...[
                  const SizedBox(height:12),
                  Text('Reset development data',style:Theme.of(context).textTheme.titleLarge),
                  const Text('Export and verify an owner backup first. Pause scheduled jobs and data entry. Accounts, credentials, counters, audit history and external file objects are preserved. Reset each school-data collection and its nested records. This may leave linked accounts needing reassignment. R2 files are not deleted.'),
                  OutlinedButton.icon(onPressed:_busy?null:_loadRoots,icon:const Icon(Icons.storage),label:const Text('Load reset collections')),
                  if(_roots.isNotEmpty)DropdownButtonFormField<String>(key:ValueKey(_root),initialValue:_root,isExpanded:true,
                    decoration:const InputDecoration(labelText:'Collection to reset'),items:[for(final root in _roots)DropdownMenuItem(value:root,child:Text(root,overflow:TextOverflow.ellipsis))],
                    onChanged:_busy?null:(v)=>setState((){_root=v;_preview=null;_backup=false;})),
                  FilledButton.tonal(onPressed:_busy||_root==null?null:_loadPreview,child:const Text('Preview next deletion batch')),
                  if(preview!=null)...[
                    const Divider(),
                    Text('Preview: ${preview['count']} records'),
                    for(final entry in portalMap(preview['counts']).entries)ListTile(
                      title:Text(entry.key),trailing:Text('${entry.value}')),
                    for(final path in (preview['paths'] as List? ?? []).whereType<String>())Text(path,style:const TextStyle(fontSize:11)),
                    if(preview['more']==true)const Text('Additional records remain. Repeat preview and confirmation after this batch.'),
                    if(preview['operationId']!=null)...[
                      CheckboxListTile(value:_backup,onChanged:_busy?null:(v)=>setState(()=>_backup=v==true),
                        title:const Text('I verified a backup and paused scheduled jobs and other data entry.')),
                      FilledButton(onPressed:_busy||!_backup?null:_delete,
                        style:FilledButton.styleFrom(backgroundColor:Theme.of(context).colorScheme.error,foregroundColor:Theme.of(context).colorScheme.onError),
                        child:const Text('Delete previewed records permanently')),
                    ],
                  ],
                ],
                if(active)OutlinedButton.icon(onPressed:()=>Navigator.push<void>(context,MaterialPageRoute(builder:(_)=>SchoolDataExplorer(role:_owner?'owner':'it_admin'))),icon:const Icon(Icons.storage),label:const Text('Browse school data and R2')),
                if(_owner)...[
                  const Divider(),
                  Text('Reset audit history',style:Theme.of(context).textTheme.titleLarge),
                  StreamBuilder<QuerySnapshot<Map<String,dynamic>>>(
                    stream:FirebaseFirestore.instance.collection('development_reset_operations').orderBy('createdAt',descending:true).limit(30).snapshots(),
                    builder:(context,snapshot){
                      if(snapshot.hasError)return const Text('Audit history unavailable.');
                      if(!snapshot.hasData)return const LinearProgressIndicator();
                      if(snapshot.data!.docs.isEmpty)return const Text('No reset operations recorded.');
                      return Column(children:[for(final doc in snapshot.data!.docs)ListTile(
                        title:Text('${doc.data()['status']} • ${doc.data()['deletedCount']??doc.data()['count']} records'),
                        subtitle:Text('Account: ${doc.data()['uid']} • ${doc.data()['root']??doc.data()['selection']}'),
                      )]);
                    }),
                ],
              ])));
          });
      }),
  );
}
