import '../data/assistant_download.dart';
import '../data/assistant_cache.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

class AssistantCachePage extends StatefulWidget {
 const AssistantCachePage({super.key});
 @override State<AssistantCachePage> createState()=>_AssistantCachePageState();
}
class _AssistantCachePageState extends State<AssistantCachePage>{
 AssistantCache? cache;
 final selected=<String>{};
 List<String> categories=[];
 final from=TextEditingController(),to=TextEditingController(),password=TextEditingController();
 int bytes=0;
 bool busy=false;
 double? progress;
 String? message,lastSync;
 @override void initState(){super.initState();final uid=FirebaseAuth.instance.currentUser?.uid;if(uid!=null){cache=AssistantCache(uid);initialize();}}
 @override void dispose(){from.dispose();to.dispose();password.dispose();super.dispose();}
 Future<void> initialize()async{
 try{
 final a=await AssistantDownload(cache!.uid).account();
 final size=await cache!.size();
 if(mounted)setState((){categories=AssistantDownload.categories[a['role']]??[];bytes=size;});
 }catch(_){if(mounted)setState(()=>message='AI download permission unavailable.');}
 }
 Future<void> run(String action)async{
 if(busy||cache==null)return;
 final start=from.text.trim(),end=to.text.trim();
 final month=RegExp(r'^\d{4}-(0[1-9]|1[0-2])$');
 if(action=='download'&&((start.isNotEmpty&&!month.hasMatch(start))||(end.isNotEmpty&&!month.hasMatch(end))||(start.isNotEmpty&&end.isNotEmpty&&start.compareTo(end)>0))){
 setState(()=>message='Enter valid YYYY-MM months.');return;
 }
 if(password.text.length<12){setState(()=>message='Enter your cache passphrase (12+ characters).');return;}
 final secret=password.text;password.clear();
 setState((){busy=true;progress=0;message=null;lastSync=null;});
 final service=AssistantDownload(cache!.uid);
 void report(int n,int total){if(mounted)setState(()=>progress=n/total);}
 try{
 if(action=='download'){await service.download(Set.of(selected),start,end,secret,report);}
 if(action=='sync'){await service.sync(secret,report);}
 final snapshot=await service.readValidated(secret);
 final size=await cache!.size();
 if(mounted)setState((){bytes=size;lastSync=snapshot['downloadedAt'] as String?;message=snapshot.isEmpty?'No cached records.':'Cache verified.';});
 }catch(_){if(mounted)setState(()=>message='Cache operation failed. Check passphrase, permissions and connection.');}
 finally{if(mounted)setState((){busy=false;progress=null;});}
 }
 Future<void> clear()async{
 final yes=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('Delete AI cache?'),content:const Text('Firestore records are unchanged.'),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Delete'))]));
 if(!mounted||yes!=true||busy)return;
 setState(()=>busy=true);
 try{await cache!.clear();if(mounted)setState((){bytes=0;lastSync=null;message='Local cache deleted.';});}
 catch(_){if(mounted)setState(()=>message='Unable to delete cache.');}
 finally{if(mounted)setState(()=>busy=false);}
 }
 @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('AI Assistant & Data Cache')),body:ListView(padding:const EdgeInsets.all(16),children:[
 const ListTile(leading:Icon(Icons.lock_outline),title:Text('Encrypted local storage'),subtitle:Text('AES-256-GCM. Online permission verification is required before reading cached records.')),
 ListTile(title:const Text('Local cache size'),subtitle:Text('${(bytes/1024/1024).toStringAsFixed(2)} MB')),
 ListTile(title:const Text('Last verified download (UTC)'),subtitle:Text(lastSync??'Unlock and verify cache to view')),
 const Text('Select categories. Downloads replace the previous snapshot. Dates filter dated records only.'),
 for(final category in categories)CheckboxListTile(title:Text(category),value:selected.contains(category),onChanged:busy?null:(v)=>setState((){if(v==true){selected.add(category);}else{selected.remove(category);}})),
 if(categories.isNotEmpty)...[
 TextField(controller:from,enabled:!busy,decoration:const InputDecoration(labelText:'From month (YYYY-MM, optional)')),
 TextField(controller:to,enabled:!busy,decoration:const InputDecoration(labelText:'To month (YYYY-MM, optional)')),
 TextField(controller:password,enabled:!busy,obscureText:true,enableSuggestions:false,autocorrect:false,decoration:const InputDecoration(labelText:'Cache passphrase (12+ characters)')),
 FilledButton.icon(onPressed:busy||selected.isEmpty?null:()=>run('download'),icon:const Icon(Icons.download),label:const Text('Download selected data')),
 OutlinedButton(onPressed:busy||bytes==0?null:()=>run('verify'),child:const Text('Unlock and verify cache')),
 OutlinedButton(onPressed:busy||bytes==0?null:()=>run('sync'),child:const Text('Refresh existing snapshot')),
 ],
 OutlinedButton.icon(onPressed:busy||cache==null?null:clear,icon:const Icon(Icons.delete_outline),label:const Text('Delete local cache')),
 if(busy)LinearProgressIndicator(value:progress),
 if(message!=null)Text(message!)
 ]));
}
