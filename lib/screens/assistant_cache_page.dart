import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../data/assistant_cache.dart';

class AssistantCachePage extends StatefulWidget {
 const AssistantCachePage({super.key});
 @override State<AssistantCachePage> createState()=>_AssistantCachePageState();
}
class _AssistantCachePageState extends State<AssistantCachePage>{
 AssistantCache? cache;
 int bytes=0;
 bool busy=false;
 String? message;
 @override void initState(){super.initState();final uid=FirebaseAuth.instance.currentUser?.uid;if(uid!=null){cache=AssistantCache(uid);refresh();}}
 Future<void> refresh()async{
 try{final size=await cache!.size();if(mounted)setState(()=>bytes=size);}
 catch(_){if(mounted)setState(()=>message='Cache unavailable.');}
 }
 Future<void> clear()async{
 final yes=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('Delete AI cache?'),content:const Text('Only downloaded local AI records will be removed. School records in Firestore are unchanged.'),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Delete'))]));
 if(!mounted||yes!=true||busy)return;
 setState(()=>busy=true);
 try{await cache!.clear();await refresh();if(mounted)setState(()=>message='Local cache deleted.');}
 catch(_){if(mounted)setState(()=>message='Unable to delete cache.');}
 finally{if(mounted)setState(()=>busy=false);}
 }
 @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('AI Assistant & Data Cache')),body:ListView(padding:const EdgeInsets.all(16),children:[
 const ListTile(leading:Icon(Icons.lock_outline),title:Text('Encrypted local storage'),subtitle:Text('AES-256-GCM, account-specific cache. A separate passphrase will be required to read downloaded records.')),
 ListTile(leading:const Icon(Icons.storage),title:const Text('Local cache size'),subtitle:Text('${(bytes/1024/1024).toStringAsFixed(2)} MB')),
 const ListTile(title:Text('Data downloads'),subtitle:Text('Selective school-record downloads are not available in this version yet.')),
 OutlinedButton.icon(onPressed:busy||cache==null?null:refresh,icon:const Icon(Icons.refresh),label:const Text('Refresh storage usage')),
 OutlinedButton.icon(onPressed:busy||cache==null?null:clear,icon:const Icon(Icons.delete_outline),label:const Text('Delete local cache')),
 if(busy)const LinearProgressIndicator(),
 if(message!=null)Text(message!)
 ]));
}
