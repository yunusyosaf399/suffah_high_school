import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../data/school_admin_client.dart';
import '../data/school_errors.dart';
import 'package:flutter/foundation.dart';
import 'package:file_picker/file_picker.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../data/school_user_service.dart';
import '../data/school_backup_repository.dart';

class BackupExportPage extends StatefulWidget {
  const BackupExportPage({super.key});
  @override
  State<BackupExportPage> createState()=>_BackupExportPageState();
}
class _BackupExportPageState extends State<BackupExportPage>{
  String format='json',status='';
  bool busy=false;
  int count=0;
  final _admin=SchoolAdminClient();
  Map<String,dynamic>? _backup;
  bool _backupBusy=false;
  String _backupError='';
  bool get _owner=>FirebaseAuth.instance.currentUser?.uid==schoolOwnerUid;
  @override void initState(){super.initState();if(_owner)_loadBackup();}
  Future<void> _loadBackup({bool start=false})async{
    if(!_owner||_backupBusy||!mounted)return;
    setState((){_backupBusy=true;_backupError='';});
    try{
      final result=await _admin.request(start?'productionBackupStart':'productionBackupStatus',start?{'confirm':true}:const {});
      if(!mounted||!_owner)return;
      setState(()=>_backup=result);
      if(start)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(result['accepted']==true?
        'Backup requested. Refresh status to check completion.':'Backup is not configured.')));
    }catch(e){if(mounted&&_owner)setState(()=>_backupError=schoolErrorMessage(e));}
    finally{if(mounted)setState(()=>_backupBusy=false);}
  }
  Future<void> _startBackup()async{
    if(!_owner||_backupBusy)return;
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('Create encrypted production backup?'),
      content:const Text('The cloud job will export Firestore, authentication records and R2 files, encrypt the archive, upload it to private Google Drive and verify the uploaded bytes. Usage charges may apply.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Start backup'))]));
    if(ok==true&&mounted&&_owner)await _loadBackup(start:true);
  }
  Future<void> _openDrive(Object? value,{bool folder=false})async{
    if(!_owner||value is! String||!RegExp(r'^[A-Za-z0-9_-]{10,200}
    if(busy||FirebaseAuth.instance.currentUser?.uid!=schoolOwnerUid)return;
    final confirm=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(
      title:const Text('Export confidential school records?'),
      content:const Text('This file contains private student, guardian, staff and financial information. Keep it in secure storage. Firestore reads may incur usage charges.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Cancel')),
        FilledButton(onPressed:()=>Navigator.pop(context,true),child:const Text('Export'))],
    ));
    if(confirm!=true||!mounted)return;
    setState((){busy=true;count=0;status='Reading Firestore…';});
    try{
      final repository=SchoolBackupRepository();
      final documents=await repository.readAll((label,n){if(mounted)setState((){status=label;count=n;});});
      if(!mounted)return;
      setState(()=>status='Preparing file…');
      final chosen=format;
      // Encode on a separate isolate where the platform supports it.
      final bytes=await compute(encodeSchoolBackupJob,(documents,chosen));
      repository.requireOwner();
      if(!mounted)return;
      final stamp=DateTime.now().toUtc().toIso8601String().replaceAll(':','-');
      final saved=await FilePicker.platform.saveFile(dialogTitle:'Save school export',
        fileName:'suffah-school-$stamp.${chosen=='csv'?'zip':chosen}',bytes:bytes);
      if(mounted)setState(()=>status=saved==null?'Save cancelled.':'Export saved: $count documents.');
    }catch(e){if(mounted)setState(()=>status='Export failed: $e');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  @override
  Widget build(BuildContext context){
    if(FirebaseAuth.instance.currentUser?.uid!=schoolOwnerUid)return Scaffold(appBar:AppBar(title:const Text('Backup & Export')),body:const Center(child:Text('Owner access only.')));
    return Scaffold(appBar:AppBar(title:const Text('Backup & Export')),body:ListView(padding:const EdgeInsets.all(16),children:[
      Card(child:Padding(padding:const EdgeInsets.all(18),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Icon(Icons.security_outlined,size:36,color:Theme.of(context).colorScheme.primary),
        const SizedBox(height:12),Text('School database export',style:Theme.of(context).textTheme.titleLarge),
        const Text('Owner only • Server data • Includes known nested collections'),
        const SizedBox(height:8),const Text('Export students, staff, fees, payroll, attendance, exams, inventory, messages, academic years, syllabus plans, teaching registers, exam drafts and school account records.'),
      ]))),
      const SizedBox(height:16),
      DropdownButtonFormField<String>(initialValue:format,decoration:const InputDecoration(labelText:'File format',border:OutlineInputBorder()),
        items:const [DropdownMenuItem(value:'json',child:Text('JSON — typed database records')),DropdownMenuItem(value:'xlsx',child:Text('Excel (.xlsx) — worksheets')),DropdownMenuItem(value:'csv',child:Text('CSV — ZIP of individual tables'))],
        onChanged:busy?null:(v){if(v!=null)setState(()=>format=v);}),
      const SizedBox(height:16),
      FilledButton.icon(onPressed:busy?null:run,icon:const Icon(Icons.download),label:const Text('Download school data')),
      if(busy)const LinearProgressIndicator(),
      if(status.isNotEmpty)Padding(padding:const EdgeInsets.symmetric(vertical:12),child:Text('$status\n$count documents read')),
      const SizedBox(height:12),
      _productionBackup(),
      const Text('Local JSON, Excel and CSV exports are not atomic snapshots. Authentication passwords, Cloudflare file contents, unknown collections and restore operations are not included. Files are not encrypted; store them securely. JSON supports a create-only local emulator recovery rehearsal; see docs/ACADEMIC_BACKUP_RECOVERY.md. Large learning resources may exceed Excel cell limits.'),
    ]));
  }
}
).hasMatch(value))return;
    try{
      final url=Uri.https('drive.google.com',folder?'/drive/folders/'+value:'/file/d/'+value+'/view');
      if(!await launchUrl(url,mode:LaunchMode.externalApplication))throw StateError('Could not open private Google Drive.');
    }catch(e){if(mounted)setState(()=>_backupError=schoolErrorMessage(e));}
  }
  Widget _productionBackup(){
    final configured=_backup?['configured']==true;
    final raw=_backup?['state'];
    final state=raw is Map?Map<String,dynamic>.from(raw):<String,dynamic>{};
    final saved=state['lastVerified'];
    final last=saved is Map?Map<String,dynamic>.from(saved):<String,dynamic>{};
    final lease=DateTime.tryParse(state['leaseUntil']?.toString()??'');
    final running=state['state']=='running'&&lease!=null&&lease.isAfter(DateTime.now());
    final stateLabel=state['state']=='running'&&!running?'Interrupted or expired — check cloud job':state['state']?.toString()??'No backup recorded';
    return Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text('Production backup — Google Drive',style:Theme.of(context).textTheme.titleLarge),
      const SizedBox(height:8),
      const Text('Encrypted Firestore, Firebase Authentication and school R2 files. Archives are stored in a private Google Drive folder, not an additional Cloudflare bucket.'),
      ListTile(contentPadding:EdgeInsets.zero,leading:const Icon(Icons.schedule),title:const Text('Daily schedule · 02:30 Pakistan time'),
        subtitle:Text(_backup==null?'Checking configuration…':configured?'Cloudflare trigger configured — check latest verification below.':'Not configured. Ask the owner/operator to provision the cloud backup job and connect Drive.')),
      ListTile(contentPadding:EdgeInsets.zero,leading:const Icon(Icons.cloud_outlined),title:const Text('Latest job status'),subtitle:Text(stateLabel+(state['finishedAt']==null?'':' · '+state['finishedAt'].toString())+(state['errorType']?.toString().isNotEmpty==true?' · '+state['errorType'].toString():''))),
      if(last['driveVerified']==true)...[
        const Divider(),
        Text('Latest verified archive',style:Theme.of(context).textTheme.titleMedium),
        SelectableText(last['archive']?.toString()??''),
        Text('Verified: '+(last['verifiedAt']?.toString()??'')+' · '+(((last['bytes'] as num? ?? 0)/1048576).toStringAsFixed(2))+' MiB'),
        SelectableText('SHA-256: '+(last['sha256']?.toString()??'')),
        const Text('Google Drive will require an authorized Google account. Use Download in Drive to save the encrypted archive locally. Recovery requires the separately held age key.'),
        Wrap(spacing:8,runSpacing:8,children:[
          FilledButton.icon(onPressed:()=>_openDrive(last['driveFileId']),icon:const Icon(Icons.download_outlined),label:const Text('Open / download encrypted backup')),
          OutlinedButton.icon(onPressed:()=>_openDrive(last['driveFolderId'],folder:true),icon:const Icon(Icons.folder_open),label:const Text('Backup history in Drive')),
        ]),
      ],
      const SizedBox(height:10),
      Wrap(spacing:8,runSpacing:8,children:[
        FilledButton.icon(onPressed:configured&&!running&&!_backupBusy?_startBackup:null,icon:const Icon(Icons.backup_outlined),label:const Text('Back up now')),
        OutlinedButton.icon(onPressed:_backupBusy?null:()=>_loadBackup(),icon:const Icon(Icons.refresh),label:const Text('Refresh status')),
      ]),
      if(_backupBusy)const LinearProgressIndicator(),
      if(_backupError.isNotEmpty)Text(_backupError,style:TextStyle(color:Theme.of(context).colorScheme.error)),
      const SizedBox(height:8),
      const Text('A verified upload is not proof of a successful restore. Live restoration is not available in the app.'),
    ])));
  }
  Future<void> run()async{
    if(busy||FirebaseAuth.instance.currentUser?.uid!=schoolOwnerUid)return;
    final confirm=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(
      title:const Text('Export confidential school records?'),
      content:const Text('This file contains private student, guardian, staff and financial information. Keep it in secure storage. Firestore reads may incur usage charges.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Cancel')),
        FilledButton(onPressed:()=>Navigator.pop(context,true),child:const Text('Export'))],
    ));
    if(confirm!=true||!mounted)return;
    setState((){busy=true;count=0;status='Reading Firestore…';});
    try{
      final repository=SchoolBackupRepository();
      final documents=await repository.readAll((label,n){if(mounted)setState((){status=label;count=n;});});
      if(!mounted)return;
      setState(()=>status='Preparing file…');
      final chosen=format;
      // Encode on a separate isolate where the platform supports it.
      final bytes=await compute(encodeSchoolBackupJob,(documents,chosen));
      repository.requireOwner();
      if(!mounted)return;
      final stamp=DateTime.now().toUtc().toIso8601String().replaceAll(':','-');
      final saved=await FilePicker.platform.saveFile(dialogTitle:'Save school export',
        fileName:'suffah-school-$stamp.${chosen=='csv'?'zip':chosen}',bytes:bytes);
      if(mounted)setState(()=>status=saved==null?'Save cancelled.':'Export saved: $count documents.');
    }catch(e){if(mounted)setState(()=>status='Export failed: $e');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  @override
  Widget build(BuildContext context){
    if(FirebaseAuth.instance.currentUser?.uid!=schoolOwnerUid)return Scaffold(appBar:AppBar(title:const Text('Backup & Export')),body:const Center(child:Text('Owner access only.')));
    return Scaffold(appBar:AppBar(title:const Text('Backup & Export')),body:ListView(padding:const EdgeInsets.all(16),children:[
      Card(child:Padding(padding:const EdgeInsets.all(18),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Icon(Icons.security_outlined,size:36,color:Theme.of(context).colorScheme.primary),
        const SizedBox(height:12),Text('School database export',style:Theme.of(context).textTheme.titleLarge),
        const Text('Owner only • Server data • Includes known nested collections'),
        const SizedBox(height:8),const Text('Export students, staff, fees, payroll, attendance, exams, inventory, messages, academic years, syllabus plans, teaching registers, exam drafts and school account records.'),
      ]))),
      const SizedBox(height:16),
      DropdownButtonFormField<String>(initialValue:format,decoration:const InputDecoration(labelText:'File format',border:OutlineInputBorder()),
        items:const [DropdownMenuItem(value:'json',child:Text('JSON — typed database records')),DropdownMenuItem(value:'xlsx',child:Text('Excel (.xlsx) — worksheets')),DropdownMenuItem(value:'csv',child:Text('CSV — ZIP of individual tables'))],
        onChanged:busy?null:(v){if(v!=null)setState(()=>format=v);}),
      const SizedBox(height:16),
      FilledButton.icon(onPressed:busy?null:run,icon:const Icon(Icons.download),label:const Text('Download school data')),
      if(busy)const LinearProgressIndicator(),
      if(status.isNotEmpty)Padding(padding:const EdgeInsets.symmetric(vertical:12),child:Text('$status\n$count documents read')),
      const SizedBox(height:12),
      Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text('Production backup & recovery',style:Theme.of(context).textTheme.titleLarge),
        const SizedBox(height:8),
        const Text('Separate from the in-app database export. Production backups run on a protected operator host, not on this device.'),
        const ListTile(contentPadding:EdgeInsets.zero,leading:Icon(Icons.schedule),title:Text('Daily backup schedule'),subtitle:Text('Owner-configured timer · default 02:30 Pakistan time.')),
        const ListTile(contentPadding:EdgeInsets.zero,leading:Icon(Icons.lock_outline),title:Text('Encrypted independent copies'),subtitle:Text('Firestore, Firebase Authentication and R2 file contents. SHA-256 is verified for both ciphertext copies.')),
        const ListTile(contentPadding:EdgeInsets.zero,leading:Icon(Icons.verified_user_outlined),title:Text('Recovery verification'),subtitle:Text('Authenticated archive extraction and isolated staging reconciliation. Live import is not available in the app.')),
        const Divider(),
        const Text('Live backup status is not connected to this screen. The operator must configure the schedule and check its receipt and recovery evidence in docs/PRODUCTION_BACKUP_RECOVERY.md. Do not assume a backup is running or verified until those checks are complete.'),
      ]))),
      const Text('Exports are not atomic snapshots. Authentication passwords, Cloudflare file contents, unknown collections and restore operations are not included. Files are not encrypted; store them securely. JSON supports a create-only local emulator recovery rehearsal; see docs/ACADEMIC_BACKUP_RECOVERY.md. Large learning resources may exceed Excel cell limits.'),
    ]));
  }
}
