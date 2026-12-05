import 'account_picture.dart';
import 'school_automation_page.dart';
import 'notification_diagnostics_page.dart';
import 'school_storage_page.dart';
import 'development_admin_page.dart';
import 'ai_configuration_page.dart';
import '../data/school_user_service.dart';
import '../data/school_sync_session.dart';
import '../data/school_downloads.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

String? _signedInUid() {
  try { return FirebaseAuth.instance.currentUser?.uid; }
  catch (_) { return null; }
}

final schoolThemeMode = ValueNotifier<ThemeMode>(ThemeMode.system);

Future<void> loadSchoolTheme() async {
  try {
    final stored=(await SharedPreferences.getInstance()).getString('school_theme');
    schoolThemeMode.value=ThemeMode.values.firstWhere((m)=>m.name==stored,orElse:()=>ThemeMode.system);
  } catch (_) {
    // The system setting remains available if local storage is unavailable.
  }
}

class SchoolSettingsButton extends StatelessWidget {
  const SchoolSettingsButton({super.key});
  @override
  Widget build(BuildContext context)=>IconButton(tooltip:'Settings',
    icon:const Icon(Icons.settings_outlined),
    onPressed:()=>Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>const SchoolSettingsPage())));
}

class SchoolSettingsPage extends StatelessWidget {
  const SchoolSettingsPage({super.key});
  @override
  Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:const Text('Settings')),
    body:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:640),
      child:ValueListenableBuilder<ThemeMode>(valueListenable:schoolThemeMode,builder:(context,mode,_)=>ListView(
        padding:const EdgeInsets.all(16),children:[
          if(_signedInUid() case final String uid) Card(child:ListTile(leading:AccountPicture(uid:uid,name:'Me'),
            title:const Text('Account picture'),subtitle:const Text('Upload, replace or remove your profile picture'),
            onTap:()=>Navigator.push<void>(context,MaterialPageRoute(builder:(_)=>const AccountPicturePage())))),
          if(_signedInUid()!=null)Card(child:ListTile(leading:const Icon(Icons.notifications_outlined),title:const Text('Automatic notices'),onTap:()=>Navigator.push<void>(context,MaterialPageRoute(builder:(_)=>const SchoolAutomationNoticesPage())))),
          if(_signedInUid()!=null)Card(child:ListTile(leading:const Icon(Icons.fact_check_outlined),title:const Text('Notification diagnostics'),subtitle:const Text('Test Android push delivery and export a diagnostic report'),onTap:()=>Navigator.push<void>(context,MaterialPageRoute(builder:(_)=>const NotificationDiagnosticsPage())))),
          if(_signedInUid()==schoolOwnerUid)Card(child:ListTile(leading:const Icon(Icons.settings_outlined),title:const Text('Automation & notifications'),onTap:()=>Navigator.push<void>(context,MaterialPageRoute(builder:(_)=>const SchoolAutomationSettingsPage())))),
          if(_signedInUid()!=null)Card(child:ListTile(
            key:const Key('school_sync_settings'),
            leading:const Icon(Icons.sync_outlined),
            title:const Text('Storage & synchronization'),
            subtitle:const Text('Encrypted local records, download status and refresh controls'),
            onTap:()=>Navigator.push<void>(context,MaterialPageRoute(builder:(_)=>const SchoolSyncSettingsPage())))),
          if(_signedInUid()==schoolOwnerUid)Card(child:ListTile(leading:const Icon(Icons.storage_outlined),title:const Text('Storage & notification cleanup'),subtitle:const Text('Firestore and Cloudflare R2 usage'),onTap:()=>Navigator.push<void>(context,MaterialPageRoute(builder:(_)=>const SchoolStoragePage())))),
          if(_signedInUid()==schoolOwnerUid)Card(child:ListTile(leading:const Icon(Icons.auto_awesome),title:const Text('AI configuration'),subtitle:const Text('Device-only Gemini API key and model'),onTap:()=>Navigator.push<void>(context,MaterialPageRoute(builder:(_)=>const AiConfigurationPage())))),
          if(_signedInUid()==schoolOwnerUid)Card(child:ListTile(leading:const Icon(Icons.admin_panel_settings_outlined),title:const Text('Development & production'),subtitle:const Text('IT access and controlled data reset'),onTap:()=>Navigator.push<void>(context,MaterialPageRoute(builder:(_)=>const DevelopmentAdminPage())))),
          Text('Appearance',style:Theme.of(context).textTheme.titleLarge),
          const Text('Choose how the school app looks on this device.'),
          const SizedBox(height:12),
          for(final choice in ThemeMode.values) Card(child:ListTile(
            leading:Icon(choice==ThemeMode.system?Icons.brightness_auto_outlined:choice==ThemeMode.dark?Icons.dark_mode_outlined:Icons.light_mode_outlined),
            title:Text(choice==ThemeMode.system?'Follow system':choice==ThemeMode.dark?'Dark theme':'Light theme'),
            trailing:Icon(choice==mode?Icons.check_circle:Icons.radio_button_unchecked),
            onTap:() async {
              schoolThemeMode.value=choice;
              try {await (await SharedPreferences.getInstance()).setString('school_theme',choice.name);}
              catch(_) {if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Theme applied for this session; preference could not be saved.')));}
            })),
        ]))),
    ));
}


/// Manages general downloaded records, never cloud records or queued teacher uploads.
class SchoolSyncSettingsPage extends StatelessWidget {
  const SchoolSyncSettingsPage({super.key});
  String _size(int bytes){
    if(bytes<1024)return '$bytes B';
    if(bytes<1048576)return '${(bytes/1024).toStringAsFixed(1)} KB';
    return '${(bytes/1048576).toStringAsFixed(2)} MB';
  }
  String _time(BuildContext context,DateTime value){
    final local=value.toLocal();
    final format=MaterialLocalizations.of(context);
    return '${format.formatShortDate(local)} · ${format.formatTimeOfDay(TimeOfDay.fromDateTime(local))}';
  }
  Future<void> _clear(BuildContext context,SchoolSyncSession sync)async{
    final confirmed=await showDialog<bool>(context:context,builder:(dialog)=>AlertDialog(
      title:const Text('Clear downloaded records?'),
      content:const Text('This clears the general local cache and pauses synchronization for this session. It does not remove school records from Firestore or Cloudflare, teacher rosters, or pending teacher attendance and marks.'),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(dialog,false),child:const Text('Cancel')),
        FilledButton(onPressed:()=>Navigator.pop(dialog,true),child:const Text('Clear and pause')),
      ],
    ));
    if(confirmed==true&&context.mounted){
      SchoolDownloads.instance.clearAndPause();
      sync.setEnabled(false);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('General cache cleared. Synchronization paused.')));
    }
  }
  @override Widget build(BuildContext context){
    final sync=SchoolSyncSession.instance;
    final downloads=SchoolDownloads.instance;
    return Scaffold(
      appBar:AppBar(title:const Text('Storage & synchronization')),
      body:SafeArea(top:false,child:Center(child:ConstrainedBox(
        constraints:const BoxConstraints(maxWidth:720),
        child:ListenableBuilder(listenable:Listenable.merge([sync,downloads]),builder:(context,_){
          final categories=downloads.supported?downloads.categories:sync.categories;
          final counts=sync.counts;
          final updated=sync.updated;
          final errors=sync.errors;
          final total=counts.values.fold<int>(0,(sum,count)=>sum+count);
          final last=updated.values.fold<DateTime?>(null,(latest,value)=>latest==null||value.isAfter(latest)?value:latest);
          final active=sync.enabled&&categories.isNotEmpty;
          final localTotal=categories.fold<int>(0,(sum,key)=>sum+(downloads.category(key)?.rows.length??0));
          final status=!sync.enabled?'Paused':categories.isEmpty?'No configured downloads':!downloads.serverVerified&&downloads.supported?'Offline / awaiting account verification':errors.isNotEmpty||downloads.errors.isNotEmpty?'Some downloads unavailable':updated.length==categories.length?'Up to date':'Waiting for server verification';
          return ListView(padding:const EdgeInsets.all(16),children:[
            Card(child:Column(children:[
              SwitchListTile(
                key:const Key('school_sync_enabled'),
                title:const Text('Automatic synchronization'),
                subtitle:const Text('Download authorized records while signed in. Applies to this app session.'),
                value:sync.enabled,onChanged:(value){
                  if(value){downloads.resume();}else{downloads.clearAndPause();}
                  sync.setEnabled(value);
                }),
              const Divider(height:1),
              ListTile(leading:const Icon(Icons.sync),title:const Text('Status'),subtitle:Text(status)),
              ListTile(leading:const Icon(Icons.memory_outlined),title:const Text('Session cache'),subtitle:Text('$total records · ${_size(sync.estimatedBytes)} estimated data size')),
              if(downloads.supported)ListTile(leading:const Icon(Icons.lock_outline),title:const Text('Encrypted local downloads'),subtitle:Text('$localTotal available records · ${_size(downloads.diskBytes)} on disk'),trailing:const Icon(Icons.chevron_right),onTap:()=>Navigator.push<void>(context,MaterialPageRoute(builder:(_)=>const DownloadedSchoolRecordsPage()))),
              ListTile(leading:const Icon(Icons.schedule_outlined),title:const Text('Last successful synchronization'),subtitle:Text(last==null?'Not yet synchronized':_time(context,last))),
              Padding(padding:const EdgeInsets.fromLTRB(16,8,16,16),child:Wrap(spacing:8,runSpacing:8,children:[
                FilledButton.icon(key:const Key('school_sync_refresh'),onPressed:active&&(!downloads.supported||downloads.serverVerified)?sync.restart:null,icon:const Icon(Icons.refresh),label:const Text('Sync now')),
                OutlinedButton.icon(key:const Key('school_sync_clear'),onPressed:sync.enabled||total>0?()=>_clear(context,sync):null,icon:const Icon(Icons.delete_outline),label:const Text('Clear cache')),
              ])),
            ])),
            const SizedBox(height:16),
            Text('Downloaded categories',style:Theme.of(context).textTheme.titleLarge),
            const SizedBox(height:8),
            if(categories.isEmpty)const Card(child:ListTile(title:Text('No synchronization categories configured'),subtitle:Text('Downloads depend on your verified school account and role.'))),
            for(final category in categories)
              Card(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[ListTile(
                leading:Icon(errors.containsKey(category)?Icons.error_outline:updated.containsKey(category)?Icons.check_circle_outline:Icons.sync),
                title:Text(category),
                subtitle:Text(!sync.enabled?'Paused':downloads.errors[category]??errors[category]??(downloads.category(category)!=null?'${downloads.category(category)!.rows.length} downloaded records · ${_time(context,downloads.category(category)!.savedAt)}':updated[category]==null?'Waiting for verified data':'${counts[category]??0} session records · ${_time(context,updated[category]!)}')),
                onTap:downloads.category(category)==null?null:()=>Navigator.push<void>(context,MaterialPageRoute(builder:(_)=>DownloadedSchoolRecordsPage(initialCategory:category))),
              ),
              if(downloads.stats[category] case final stats?)
                Padding(padding:const EdgeInsets.fromLTRB(16,0,16,12),
                  child:Text(
                    'Last check: ${_time(context,stats.checkedAt)} · +${stats.delta.added} new · ${stats.delta.modified} changed · ${stats.delta.removed} removed\n'
                    '${stats.shardsWritten} encrypted data chunks written · ${stats.checkpointWritten?'Checkpoint updated':'No disk rewrite needed'}',
                    style:Theme.of(context).textTheme.bodySmall)),
              ])),
            const SizedBox(height:12),
            const Text('Downloaded records are read-only snapshots, valid for up to seven days. The local size excludes teacher outbox jobs, attachments and other caches. Financial transactions, edits and result publication still require live verification.'),
          ]);
        }),
      ))),
    );
  }
}


/// Dedicated snapshot viewer: deliberately has no edit, payment, submission,
/// printing or export actions. Never supplies stale data to business logic.
class DownloadedSchoolRecordsPage extends StatefulWidget {
  const DownloadedSchoolRecordsPage({super.key,this.initialCategory});
  final String? initialCategory;
  @override State<DownloadedSchoolRecordsPage> createState()=>_DownloadedSchoolRecordsPageState();
}
class _DownloadedSchoolRecordsPageState extends State<DownloadedSchoolRecordsPage> {
  String? _selected;
  String _search='';
  @override void initState(){super.initState();_selected=widget.initialCategory;}
  String _label(String key){
    const labels={'fullName':'Name','studentName':'Student','staffName':'Staff','classId':'Class',
      'className':'Class','rollNo':'Roll no.','admissionNo':'Admission no.','staffNo':'Staff no.',
      'amountMinor':'Amount','paidMinor':'Paid','examDate':'Exam date','dueDate':'Due date',
      'maxMarks':'Maximum marks','resultStatus':'Result status','roleType':'Role'};
    return labels[key]??(key.isEmpty?key:key[0].toUpperCase()+key.substring(1));
  }
  String _value(String key,Object? value){
    if(value is num&&(key=='amountMinor'||key=='paidMinor'))return 'PKR ${(value/100).toStringAsFixed(2)}';
    if(key=='active'&&value is bool)return value?'Yes':'No';
    return value?.toString()??'';
  }
  String _title(Map<String,dynamic> row){
    for(final key in ['fullName','name','title','studentName','staffName','subject','date','id']){
      final value=row[key]?.toString()??'';
      if(value.isNotEmpty)return value;
    }
    return 'Downloaded record';
  }
  @override Widget build(BuildContext context){
    final downloads=SchoolDownloads.instance;
    return Scaffold(appBar:AppBar(title:const Text('Downloaded school records')),
      body:ListenableBuilder(listenable:downloads,builder:(context,_){
        final categories=downloads.categories;
        final selected=categories.contains(_selected)?_selected:(categories.isEmpty?null:categories.first);
        final data=selected==null?null:downloads.category(selected);
        final needle=_search.trim().toLowerCase();
        final rows=(data?.rows??const <Map<String,dynamic>>[]).where((row)=>
          needle.isEmpty||row.values.any((value)=>value.toString().toLowerCase().contains(needle))).toList();
        return Column(children:[
          Padding(padding:const EdgeInsets.fromLTRB(16,12,16,6),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            const Text('Read-only local copies. Records may have changed on the server.'),
            const SizedBox(height:8),
            if(categories.isNotEmpty)DropdownButtonFormField<String>(
              key:ValueKey(selected),initialValue:selected,isExpanded:true,
              decoration:const InputDecoration(labelText:'Category',border:OutlineInputBorder()),
              items:categories.map((name)=>DropdownMenuItem(value:name,child:Text(name,overflow:TextOverflow.ellipsis))).toList(),
              onChanged:(value)=>setState(()=>_selected=value)),
            if(data!=null)...[
              const SizedBox(height:8),
              Text('${data.rows.length} downloaded · ${data.savedAt.toLocal().toString().substring(0,16)}'),
              if(data.truncated)const Text('This is a bounded snapshot, not a complete historical register.'),
              const SizedBox(height:8),
              TextField(decoration:const InputDecoration(prefixIcon:Icon(Icons.search),hintText:'Search downloaded records'),
                onChanged:(value)=>setState(()=>_search=value)),
            ],
          ])),
          if(data==null)Expanded(child:Center(child:Padding(padding:const EdgeInsets.all(24),child:Text(
            downloads.paused?'Downloads are paused. Enable synchronization in settings.':
            (selected==null?null:downloads.errors[selected])??'No valid downloaded records. Connect to verify your account and download this category.',
            textAlign:TextAlign.center)))),
          if(data!=null&&rows.isEmpty)const Expanded(child:Center(child:Text('No matching downloaded records'))),
          if(data!=null&&rows.isNotEmpty)Expanded(child:ListView.builder(
            padding:const EdgeInsets.fromLTRB(12,4,12,16),itemCount:rows.length,
            itemBuilder:(context,index){
              final row=rows[index];
              final details=row.entries.where((e)=>e.key!='id'&&e.value!=null&&e.value.toString().isNotEmpty)
                .map((e)=>'${_label(e.key)}: ${_value(e.key,e.value)}').join(' · ');
              return Card(child:ListTile(title:Text(_title(row)),subtitle:Text(details.isEmpty?(row['id']?.toString()??''):details)));
            })),
        ]);
      }));
  }
}
