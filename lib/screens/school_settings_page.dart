import 'account_picture.dart';
import 'school_automation_page.dart';
import 'notification_diagnostics_page.dart';
import 'school_storage_page.dart';
import 'development_admin_page.dart';
import 'ai_configuration_page.dart';
import '../data/school_user_service.dart';
import '../data/school_sync_session.dart';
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
            subtitle:const Text('Session data, download status and refresh controls'),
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


/// Only the application's session cache is managed here, never cloud records.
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
      title:const Text('Clear session data?'),
      content:const Text('This removes downloaded records from the application session and pauses automatic synchronization. School records in Firestore and Cloudflare will not be deleted. You can enable synchronization again at any time.'),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(dialog,false),child:const Text('Cancel')),
        FilledButton(onPressed:()=>Navigator.pop(dialog,true),child:const Text('Clear and pause')),
      ],
    ));
    if(confirmed==true&&context.mounted){
      sync.setEnabled(false);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Session cache cleared. Synchronization paused.')));
    }
  }
  @override Widget build(BuildContext context){
    final sync=SchoolSyncSession.instance;
    return Scaffold(
      appBar:AppBar(title:const Text('Storage & synchronization')),
      body:SafeArea(top:false,child:Center(child:ConstrainedBox(
        constraints:const BoxConstraints(maxWidth:720),
        child:ListenableBuilder(listenable:sync,builder:(context,_){
          final categories=sync.categories;
          final counts=sync.counts;
          final updated=sync.updated;
          final errors=sync.errors;
          final total=counts.values.fold<int>(0,(sum,count)=>sum+count);
          final last=updated.values.fold<DateTime?>(null,(latest,value)=>latest==null||value.isAfter(latest)?value:latest);
          final active=sync.enabled&&categories.isNotEmpty;
          final status=!sync.enabled?'Paused':categories.isEmpty?'No configured downloads':errors.isNotEmpty?'Some downloads unavailable':updated.length==categories.length?'Up to date':'Waiting for server verification';
          return ListView(padding:const EdgeInsets.all(16),children:[
            Card(child:Column(children:[
              SwitchListTile(
                key:const Key('school_sync_enabled'),
                title:const Text('Automatic synchronization'),
                subtitle:const Text('Download authorized records while signed in. Applies to this app session.'),
                value:sync.enabled,onChanged:sync.setEnabled),
              const Divider(height:1),
              ListTile(leading:const Icon(Icons.sync),title:const Text('Status'),subtitle:Text(status)),
              ListTile(leading:const Icon(Icons.memory_outlined),title:const Text('Session cache'),subtitle:Text('$total records · ${_size(sync.estimatedBytes)} estimated data size')),
              ListTile(leading:const Icon(Icons.schedule_outlined),title:const Text('Last successful synchronization'),subtitle:Text(last==null?'Not yet synchronized':_time(context,last))),
              Padding(padding:const EdgeInsets.fromLTRB(16,8,16,16),child:Wrap(spacing:8,runSpacing:8,children:[
                FilledButton.icon(key:const Key('school_sync_refresh'),onPressed:active?sync.restart:null,icon:const Icon(Icons.refresh),label:const Text('Sync now')),
                OutlinedButton.icon(key:const Key('school_sync_clear'),onPressed:sync.enabled||total>0?()=>_clear(context,sync):null,icon:const Icon(Icons.delete_outline),label:const Text('Clear cache')),
              ])),
            ])),
            const SizedBox(height:16),
            Text('Downloaded categories',style:Theme.of(context).textTheme.titleLarge),
            const SizedBox(height:8),
            if(categories.isEmpty)const Card(child:ListTile(title:Text('No synchronization categories configured'),subtitle:Text('Downloads depend on your verified school account and role.'))),
            for(final category in categories)
              Card(child:ListTile(
                leading:Icon(errors.containsKey(category)?Icons.error_outline:updated.containsKey(category)?Icons.check_circle_outline:Icons.sync),
                title:Text(category),
                subtitle:Text(!sync.enabled?'Paused':errors[category]??(updated[category]==null?'Waiting for verified data':'${counts[category]??0} records · ${_time(context,updated[category]!)}')),
              )),
            const SizedBox(height:12),
            const Text('These figures describe the temporary application session cache, not disk usage or total cloud storage. Downloads are bounded by the configured queries. Messages, calls and financial transactions continue using their existing services. Clearing this cache does not delete school records.'),
          ]);
        }),
      ))),
    );
  }
}
