import '../data/assistant_download.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../data/assistant_cache.dart';

class AssistantCachePage extends StatefulWidget {
 const AssistantCachePage({super.key});
 @override State<AssistantCachePage> createState()=>_AssistantCachePageState();
}
class _AssistantCachePageState extends State<AssistantCachePage>{
 AssistantCache? cache;
 final selected=<String>{};
 List<String> categories=[];
 final from=TextEditingController(),to=TextEditingController(),password=TextEditingController();
 double? progress;
 @override void dispose(){from.dispose();to.dispose();password.dispose();super.dispose();}
 Future<void> loadCategories()async{try{final a=await AssistantDownload(cache!.uid).account();if(mounted)setState(()=>categories=AssistantDownload.categories[a['role']]??[]);}catch(_){if(mounted)setState(()=>message='AI download permission unavailable.');}}
 Future<void> download()async{
 final start=from.text.trim(),end=to.text.trim();
 final month=RegExp(r'^\\d{4}-(0[1-9]|1[0-2])
 bool busy=false;
 String? message;
 @override void initState(){super.initState();final uid=FirebaseAuth.instance.currentUser?.uid;if(uid!=null){cache=AssistantCache(uid);refresh();loadCategories();}}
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
 const ListTile(title:Text('Data downloads'),subtitle:Text('Select categories. A new download replaces the previous snapshot. Dates filter dated records only.')),
 for(final category in categories)CheckboxListTile(title:Text(category),value:selected.contains(category),onChanged:busy?null:(v)=>setState((){if(v==true){selected.add(category);}else{selected.remove(category);}})),
 if(categories.isNotEmpty)...[
 TextField(controller:from,enabled:!busy,decoration:const InputDecoration(labelText:'From month (YYYY-MM, optional)')),
 TextField(controller:to,enabled:!busy,decoration:const InputDecoration(labelText:'To month (YYYY-MM, optional)')),
 TextField(controller:password,enabled:!busy,obscureText:true,enableSuggestions:false,autocorrect:false,decoration:const InputDecoration(labelText:'Cache passphrase (12+ characters)')),
 FilledButton.icon(onPressed:busy||selected.isEmpty?null:download,icon:const Icon(Icons.download),label:const Text('Download selected data')),
 ],
 OutlinedButton.icon(onPressed:busy||cache==null?null:refresh,icon:const Icon(Icons.refresh),label:const Text('Refresh storage usage')),
 OutlinedButton.icon(onPressed:busy||cache==null?null:clear,icon:const Icon(Icons.delete_outline),label:const Text('Delete local cache')),
 if(busy)LinearProgressIndicator(value:progress),
 if(message!=null)Text(message!)
 ]));
}
);
 if((start.isNotEmpty&&!month.hasMatch(start))||(end.isNotEmpty&&!month.hasMatch(end))||(start.isNotEmpty&&end.isNotEmpty&&start.compareTo(end)>0)||password.text.length<12){setState(()=>message='Enter valid YYYY-MM months and a passphrase of at least 12 characters.');return;}
 final secret=password.text;password.clear();
 setState((){busy=true;progress=0;message=null;});
 try{await AssistantDownload(cache!.uid).download(Set.of(selected),start,end,secret,(n,total){if(mounted)setState(()=>progress=n/total);});await refresh();if(mounted)setState(()=>message='Encrypted download saved. Previous snapshot replaced.');}
 catch(_){if(mounted)setState(()=>message='Download failed. Check permissions, date range and connection.');}
 finally{if(mounted)setState((){busy=false;progress=null;});}
 }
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
