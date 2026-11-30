import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../data/school_user_service.dart';
import '../data/school_errors.dart';

const schoolAutomationCategories=<String,String>{
 'feeDue':'Monthly tuition / transport reminder','feeOverdue':'Outstanding monthly fee reminder',
 'absence':'Recorded student absence','examPublished':'New examination schedule',
 'examReminder':'Upcoming examination','resultReleased':'Released results',
 'syllabusDeadline':'Teaching deadlines','syllabusRevision':'Approved syllabus revisions',
 'classwork':'New / upcoming homework and assignments','salaryGenerated':'Salary bill generated',
 'salaryPaid':'Salary fully paid','lowStock':'Low inventory','contractExpiry':'Staff contracts approaching expiry',
};

class SchoolAutomationSettingsPage extends StatefulWidget{
 const SchoolAutomationSettingsPage({super.key});
 @override State<SchoolAutomationSettingsPage> createState()=>_SchoolAutomationSettingsPageState();
}
class _SchoolAutomationSettingsPageState extends State<SchoolAutomationSettingsPage>{
 final db=FirebaseFirestore.instance;
 late final ref=db.collection('school_automation').doc('settings');
 bool busy=true,ready=false,enabled=false,push=false;
 int minute=390,feeDay=5,overdueDay=10,repeatDays=7,examLead=1,deadlineLead=7,contractLead=30;
 final categories={for(final k in schoolAutomationCategories.keys)k:false};
 Map<String,dynamic>? runtime;String? error;
 @override void initState(){super.initState();_load();}
 Future<void> _load()async{
  setState(()=>busy=true);
  try{
   final data=(await ref.get(const GetOptions(source:Source.server)).timeout(const Duration(seconds:15))).data()??{};
   final status=(await db.collection('school_automation').doc('runtime').get(const GetOptions(source:Source.server)).timeout(const Duration(seconds:15))).data();
   if(!mounted)return;
   setState((){
    enabled=data['enabled']==true;push=data['push']==true;
    minute=data['minute'] as int? ?? 390;feeDay=data['feeDay'] as int? ?? 5;overdueDay=data['overdueDay'] as int? ?? 10;
    repeatDays=data['repeatDays'] as int? ?? 7;examLead=data['examLead'] as int? ?? 1;deadlineLead=data['deadlineLead'] as int? ?? 7;contractLead=data['contractLead'] as int? ?? 30;
    for(final k in categories.keys)categories[k]=(data['categories'] as Map?)?[k]==true;
    runtime=status;ready=true;error=null;
   });
  }catch(e){if(mounted)setState(()=>error=schoolErrorMessage(e));}
  finally{if(mounted)setState(()=>busy=false);}
 }
 Future<void> _save()async{
  if(busy||!ready)return;
  if(overdueDay<feeDay){setState(()=>error='The overdue day must not precede the monthly reminder day.');return;}
  setState(()=>busy=true);
  try{
   await ref.set({'enabled':enabled,'push':push,'minute':minute,'feeDay':feeDay,'overdueDay':overdueDay,
    'repeatDays':repeatDays,'examLead':examLead,'deadlineLead':deadlineLead,'contractLead':contractLead,
    'categories':categories,'updatedAt':FieldValue.serverTimestamp()}).timeout(const Duration(seconds:15));
   if(mounted){setState(()=>error=null);ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Automation settings saved.')));}
  }catch(e){if(mounted)setState(()=>error=schoolErrorMessage(e));}
  finally{if(mounted)setState(()=>busy=false);}
 }
 Widget _number(String name,int value,int min,int max,ValueChanged<int> change)=>ListTile(title:Text(name),trailing:DropdownButton<int>(value:value,
  items:[for(var i=min;i<=max;i++)DropdownMenuItem(value:i,child:Text(i.toString()))],onChanged:busy||!ready?null:(v){if(v!=null)setState(()=>change(v));}));
 @override Widget build(BuildContext context){
  if(FirebaseAuth.instance.currentUser?.uid!=schoolOwnerUid)return const Scaffold(body:Center(child:Text('Owner access required.')));
  return Scaffold(appBar:AppBar(title:const Text('Automation & notifications'),actions:[IconButton(tooltip:'Reload settings',onPressed:busy?null:_load,icon:const Icon(Icons.refresh))]),
   body:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:800),child:ListView(padding:const EdgeInsets.all(16),children:[
    if(busy)const LinearProgressIndicator(),if(error!=null)Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
    Card(child:Column(children:[
     ListTile(title:const Text('Worker status'),subtitle:Text(runtime==null?'No Worker check yet. Deploy the Cloudflare Worker first.':
      'Cycle: '+(runtime!['cycle']??'').toString()+' · '+(runtime!['complete']==true?'Complete':'In progress')+
      '\nAccounts processed: '+(runtime!['processed']??0).toString()+' · Failed accounts: '+(runtime!['errors']??0).toString()+' · Push failures: '+(runtime!['pushFailures']??0).toString())),
     SwitchListTile(title:const Text('Enable school automation'),subtitle:const Text('Daily background scan; no school computer needs to remain on.'),value:enabled,onChanged:busy||!ready?null:(v)=>setState(()=>enabled=v)),
     SwitchListTile(title:const Text('Android push notifications'),subtitle:const Text('Generic private tray alerts; all notices are retained in the app.'),value:push,onChanged:busy||!ready?null:(v)=>setState(()=>push=v)),
     ListTile(title:const Text('Daily scan start (Pakistan time)'),subtitle:Text((minute~/60).toString().padLeft(2,'0')+':'+(minute%60).toString().padLeft(2,'0')),onTap:busy||!ready?null:()async{
      final t=await showTimePicker(context:context,initialTime:TimeOfDay(hour:minute~/60,minute:minute%60));if(t!=null&&mounted)setState(()=>minute=t.hour*60+t.minute);
     }),
    ])),
    const Text('Accounts are processed gradually. Notices are not instantaneous. A new scan starts after the previous scan finishes.'),
    Text('Notification categories',style:Theme.of(context).textTheme.titleLarge),
    for(final e in schoolAutomationCategories.entries)SwitchListTile(title:Text(e.value),value:categories[e.key]!,onChanged:busy||!ready?null:(v)=>setState(()=>categories[e.key]=v)),
    _number('Monthly fee reminder day',feeDay,1,28,(v)=>feeDay=v),
    _number('Current month overdue reminder day',overdueDay,1,28,(v)=>overdueDay=v),
    _number('Recurring reminder interval (days)',repeatDays,1,28,(v)=>repeatDays=v),
    _number('Exam reminder lead (days)',examLead,0,7,(v)=>examLead=v),
    _number('Syllabus deadline lead (days)',deadlineLead,0,30,(v)=>deadlineLead=v),
    _number('Contract expiry lead (days)',contractLead,1,90,(v)=>contractLead=v),
    const Text('Fee dates are reminder policy only. No fees, salary bills, attendance, marks or other school records are changed.'),
    FilledButton.icon(onPressed:busy||!ready?null:_save,icon:const Icon(Icons.save_outlined),label:const Text('Save settings')),
   ]))));
 }
}

class SchoolAutomationNoticesPage extends StatefulWidget{
 const SchoolAutomationNoticesPage({super.key});
 @override State<SchoolAutomationNoticesPage> createState()=>_SchoolAutomationNoticesPageState();
}
class _SchoolAutomationNoticesPageState extends State<SchoolAutomationNoticesPage>{
 final uid=FirebaseAuth.instance.currentUser?.uid;
 List<QueryDocumentSnapshot<Map<String,dynamic>>> rows=[];
 bool busy=false;String? error;
 @override void initState(){super.initState();_load();}
 bool get same=>mounted&&uid!=null&&FirebaseAuth.instance.currentUser?.uid==uid;
 Future<void> _load()async{
  if(!same||busy)return;setState(()=>busy=true);
  try{
   final result=await FirebaseFirestore.instance.collection('automation_inboxes').doc(uid!).collection('notices').orderBy('createdAt',descending:true).limit(100).get(const GetOptions(source:Source.server)).timeout(const Duration(seconds:15));
   if(same)setState((){rows=result.docs;error=null;});
  }catch(e){if(same)setState(()=>error=schoolErrorMessage(e));}
  finally{if(mounted)setState(()=>busy=false);}
 }
 Future<void> _read(QueryDocumentSnapshot<Map<String,dynamic>> row)async{
  if(!same||busy)return;
  try{await row.reference.update({'read':true,'readAt':FieldValue.serverTimestamp()}).timeout(const Duration(seconds:15));await _load();}
  catch(e){if(same)setState(()=>error=schoolErrorMessage(e));}
 }
 @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Automatic notices'),actions:[IconButton(tooltip:'Refresh notices',onPressed:busy?null:_load,icon:const Icon(Icons.refresh))]),
  body:!same?const Center(child:Text('Sign in to view notices.')):ListView(padding:const EdgeInsets.all(16),children:[
   const Text('Latest 100 automatic school reminders. Open the relevant school section for current records.'),
   if(busy)const LinearProgressIndicator(),if(error!=null)Text(error!),if(!busy&&error==null&&rows.isEmpty)const Text('No automatic notices yet.'),
   for(final row in rows)Card(child:ListTile(leading:Icon(row.data()['read']==true?Icons.notifications_none:Icons.notifications_active_outlined),
    title:Text((row.data()['title']??'School notice').toString()),subtitle:Text((row.data()['detail']??'').toString()),
    trailing:row.data()['read']==true?const Icon(Icons.check):TextButton(onPressed:busy?null:()=>_read(row),child:const Text('Mark read')))),
  ]));
}
