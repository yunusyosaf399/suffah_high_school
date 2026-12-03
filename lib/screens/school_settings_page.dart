import 'account_picture.dart';
import 'school_automation_page.dart';
import 'notification_diagnostics_page.dart';
import 'school_storage_page.dart';
import 'development_admin_page.dart';
import 'ai_configuration_page.dart';
import '../data/school_user_service.dart';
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
