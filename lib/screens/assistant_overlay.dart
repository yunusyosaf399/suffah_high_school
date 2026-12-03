import 'assistant_report.dart';
import '../data/ai_vault.dart';
import '../data/school_syllabus_ai.dart';
import '../data/school_user_service.dart';
import '../data/assistant_query.dart';
import '../data/assistant_download.dart';
import '../data/assistant_local_analysis.dart';
import 'dart:async';
import '../data/assistant_history.dart';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

class AssistantOverlay extends StatelessWidget {
 const AssistantOverlay({super.key,required this.child,required this.navigatorKey});
 final GlobalKey<NavigatorState> navigatorKey;
 final Widget child;
 @override Widget build(BuildContext context)=>StreamBuilder<User?>(
 stream:FirebaseAuth.instance.authStateChanges(),builder:(context,auth){
 final uid=auth.data?.uid;
 if(uid==null)return child;
 return StreamBuilder<DocumentSnapshot<Map<String,dynamic>>>(
 key:ValueKey(uid),stream:FirebaseFirestore.instance.collection('users').doc(uid).snapshots(includeMetadataChanges:true),
 builder:(context,snapshot){
 final data=snapshot.data?.data();
 final allowed=!snapshot.hasError&&snapshot.data?.metadata.isFromCache==false&&data?['active']==true&&data?['removed']!=true&&
 data!=null&&(data['role']=='owner'?uid==schoolOwnerUid&&accountPermissions(data['permissions'])['ai_assistant']!=false:const ['principal','teacher','parent','examiner','canteen_seller','inventory_manager'].contains(data['role'])&&accountPermissions(data['permissions'])['ai_assistant']==true);
 return Stack(fit:StackFit.expand,children:[child,if(allowed)Positioned(right:16,bottom:16,child:SafeArea(child:Material(type:MaterialType.transparency,child:FloatingActionButton(
 heroTag:null,onPressed:(){final nav=navigatorKey.currentState;final dialogContext=nav?.overlay?.context;if(dialogContext!=null)showDialog<void>(context:dialogContext,builder:(_)=>AssistantChat(uid:uid));},child:const Icon(Icons.smart_toy_outlined,semanticLabel:'Suffah AI assistant')))))]);
 });
 });
}
class AssistantChat extends StatefulWidget {
 const AssistantChat({super.key,required this.uid});
 final String uid;
 @override State<AssistantChat> createState()=>_AssistantChatState();
}
class _AssistantChatState extends State<AssistantChat>{
 final input=TextEditingController();
 final messages=<MapEntry<bool,String>>[];
 late final history=AssistantHistory(widget.uid);
 final password=TextEditingController();
 List<Map<String,dynamic>> conversations=[];
 int current=-1;
 bool unlocked=false;
 String? notice;
 StreamSubscription<User?>? authWatch;
 @override void initState(){super.initState();authWatch=FirebaseAuth.instance.authStateChanges().listen((u){if(u?.uid!=widget.uid&&mounted){history.lock();setState((){unlocked=false;messages.clear();conversations.clear();current=-1;input.clear();password.clear();});}});}
 Future<void> unlock()async{
 if(busy)return;final secret=password.text;password.clear();setState(()=>busy=true);
 try{final rows=await history.unlock(secret);if(!mounted)return;setState((){conversations=rows;unlocked=true;notice=null;select(rows.isEmpty?-1:rows.length-1);});}
 catch(_){if(mounted)setState(()=>notice='Unable to unlock history. Check your passphrase.');}
 finally{if(mounted)setState(()=>busy=false);}
 }
 void select(int index){current=index;messages.clear();if(index>=0){for(final m in (conversations[index]['messages'] as List).whereType<Map>()){messages.add(MapEntry(m['user']==true,m['text'] as String));}}}
 Future<void> persist()async{
 if(current<0){if(messages.isEmpty)return;final first=messages.first.value;conversations.add({'title':first.length>48?first.substring(0,48):first,'messages':[]});current=conversations.length-1;}
 conversations[current]['messages']=[for(final m in messages){'user':m.key,'text':m.value}];
 await history.save(conversations);
 }
 Future<void> manage(bool all)async{
 if(busy||!unlocked)return;
 final yes=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:Text(all?'Clear all chats?':'Delete this chat?'),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Delete'))]));
 if(!mounted||yes!=true||busy||!unlocked)return;
 setState(()=>busy=true);
 try{final next=List<Map<String,dynamic>>.of(conversations);if(all){next.clear();}else if(current>=0){next.removeAt(current);}await history.save(next);if(mounted)setState((){conversations=next;select(-1);});}catch(_){if(mounted)setState(()=>notice='Could not delete history.');}finally{if(mounted)setState(()=>busy=false);}
 }
 Future<void> localSummary()async{
 if(busy||!unlocked)return;
 final service=AssistantDownload(widget.uid);
 final secret=TextEditingController();
 final query=TextEditingController();
 String? category;
 String? passphrase;
 setState(()=>busy=true);
 try{
 final account=await service.account();
 if(!mounted||!unlocked)return;
 final choices=AssistantDownload.categories[account['role']]??[];
 if(choices.isEmpty)return;
 category=choices.first;
 final accepted=await showDialog<bool>(context:context,builder:(c)=>StatefulBuilder(builder:(c,update)=>AlertDialog(
 title:const Text('Analyze local school data'),
 content:Column(mainAxisSize:MainAxisSize.min,children:[
 const Text('Uses the downloaded snapshot only. No records are sent to Gemini.'),
 TextField(controller:query,maxLength:500,decoration:const InputDecoration(labelText:'Optional question',hintText:'Fees this month')),
 const Text('Leave question empty for a category summary.'),
 DropdownButton<String>(value:category,isExpanded:true,items:[for(final choice in choices)DropdownMenuItem(value:choice,child:Text(choice))],onChanged:(v)=>update(()=>category=v)),
 TextField(controller:secret,obscureText:true,enableSuggestions:false,autocorrect:false,decoration:const InputDecoration(labelText:'School data cache passphrase')),
 ]),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Analyze'))])));
 if(accepted!=true||!mounted||!unlocked)return;
 passphrase=secret.text;secret.clear();
 final snapshot=await service.readValidated(passphrase);
 if(!mounted||!unlocked||FirebaseAuth.instance.currentUser?.uid!=widget.uid)return;
 final question=query.text.trim();
 Map<String,dynamic>? reportSnapshot=question.isEmpty?snapshot:null;
 String? reportCategory=question.isEmpty?category:null;
 final answer=question.isEmpty?AssistantLocalAnalysis.summarize(snapshot,category!):AssistantQuery.answer(snapshot,question,onSelection:(data,kind){reportSnapshot=data;reportCategory=kind;});
 // Sensitive school summaries are displayed separately, not persisted in chat history.
 await showDialog<void>(context:context,builder:(c)=>AlertDialog(title:const Text('Local school-data summary'),content:SizedBox(width:520,child:SingleChildScrollView(child:reportSnapshot==null||reportCategory==null?SelectableText(answer):AssistantReport(snapshot:reportSnapshot!,category:reportCategory!,summary:answer))),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('Close'))]));
 }catch(_){if(mounted)setState(()=>notice='Local analysis unavailable. Verify access, cache and passphrase.');}
 finally{secret.dispose();query.dispose();if(mounted)setState(()=>busy=false);}
 }
 final client=http.Client();
 bool busy=false;
 static const endpoint=String.fromEnvironment('SCHOOL_AI_ASSISTANT_URL');
 @override void dispose(){authWatch?.cancel();history.lock();password.dispose();client.close();input.dispose();super.dispose();}
 Future<void> send()async{
 final question=input.text.trim();if(!unlocked||busy||question.isEmpty||question.length>2000)return;
 final consent=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('Send to AI provider?'),content:const Text('Your question will be sent to the configured AI provider or school gateway. Do not include student names, IDs, financial details or other private information.'),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Send'))]));
 if(!mounted||consent!=true||busy)return;
 setState((){busy=true;notice=null;messages.add(MapEntry(true,question));input.clear();});
 try{
 await persist();
 await AssistantDownload(widget.uid).account();
 if(widget.uid==schoolOwnerUid){
 final vault=AiVault.instance;
 if(!vault.unlocked)throw StateError('Unlock the API vault in Settings → AI Configuration, then reopen the assistant.');
 final settings=vault.data;
 if(!settings.fallback&&settings.blockedReason(settings.primary)!=null)throw StateError('Primary AI provider is unavailable: '+settings.blockedReason(settings.primary)!);
 final service=SchoolSyllabusAi();
 try{
 final answer=await service.generateTimetableJson('You are Suffah High School assistant. Answer general questions in the user language. You have no school records. Do not invent records or claim to perform actions. Answer in plain text.\nQuestion: '+question,validate:(text){});
 await AssistantDownload(widget.uid).account();
 if(mounted&&unlocked&&FirebaseAuth.instance.currentUser?.uid==widget.uid){setState(()=>messages.add(MapEntry(false,answer)));await persist();}
 }finally{service.close();}
 return;
 }
 final uri=Uri.tryParse(endpoint);
 if(uri==null||uri.scheme!='https'||uri.host.isEmpty||uri.userInfo.isNotEmpty||uri.path!='/v1/assistant/chat')throw StateError('Assistant gateway is not configured.');
 final user=FirebaseAuth.instance.currentUser;
 if(user?.uid!=widget.uid)throw StateError('Sign in again.');
 final token=await user!.getIdToken();
 if(token==null||token.isEmpty)throw StateError('Sign in again.');
 final request=http.Request('POST',uri)..followRedirects=false..headers.addAll({'Authorization':'Bearer $token','Content-Type':'application/json'})..body=jsonEncode({'question':question});
 final response=await (()async=>http.Response.fromStream(await client.send(request)))().timeout(const Duration(seconds:45));
 if(response.statusCode!=200)throw StateError(response.statusCode==403?'AI access is not enabled.':response.statusCode==429?'AI request limit reached. Try again later.':'Assistant service unavailable.');
 final answer=(jsonDecode(response.body) as Map)['answer'];
 if(answer is! String||answer.isEmpty)throw StateError('No answer returned.');
 if(mounted&&unlocked&&FirebaseAuth.instance.currentUser?.uid==widget.uid){setState(()=>messages.add(MapEntry(false,answer)));await persist();}
 }catch(e){if(mounted&&unlocked&&FirebaseAuth.instance.currentUser?.uid==widget.uid)setState(()=>notice=e is StateError?e.message.toString():'Unable to connect or save history.');}
 finally{if(mounted)setState(()=>busy=false);}
 }
 @override Widget build(BuildContext context){
 final size=MediaQuery.sizeOf(context);final wide=size.width>=800;
 return Dialog(alignment:wide?Alignment.centerRight:Alignment.bottomCenter,insetPadding:const EdgeInsets.all(12),child:SizedBox(width:wide?440:size.width,height:size.height*.82,child:Padding(padding:const EdgeInsets.all(16),child:Column(children:[
 Row(children:[const Icon(Icons.smart_toy_outlined),const SizedBox(width:8),const Expanded(child:Text('Suffah AI Assistant')),IconButton(onPressed:()=>Navigator.pop(context),icon:const Icon(Icons.close))]),
 const Text('General AI questions or private local school-data summaries.'),
 const Divider(),
 if(notice!=null)Text(notice!),
 if(!unlocked)...[
 const Text('Unlock local chat history. On first use, choose a passphrase of at least 12 characters.'),
 TextField(controller:password,obscureText:true,enabled:!busy,enableSuggestions:false,autocorrect:false,decoration:const InputDecoration(labelText:'History passphrase')),
 FilledButton(onPressed:busy?null:unlock,child:const Text('Unlock')),
 const Spacer(),
 ]else...[
 Row(children:[Expanded(child:DropdownButton<int>(isExpanded:true,value:current,items:[const DropdownMenuItem(value:-1,child:Text('New chat')),for(var i=0;i<conversations.length;i++)DropdownMenuItem(value:i,child:Text(conversations[i]['title'] as String,overflow:TextOverflow.ellipsis))],onChanged:busy?null:(v)=>setState(()=>select(v??-1)))),IconButton(tooltip:'New chat',onPressed:busy?null:()=>setState(()=>select(-1)),icon:const Icon(Icons.add)),IconButton(tooltip:'Delete chat',onPressed:busy||current<0?null:()=>manage(false),icon:const Icon(Icons.delete_outline)),IconButton(tooltip:'Clear all chats',onPressed:busy?null:()=>manage(true),icon:const Icon(Icons.delete_sweep_outlined))]),
 OutlinedButton.icon(onPressed:busy?null:localSummary,icon:const Icon(Icons.analytics_outlined),label:const Text('Analyze local school data')),
 Expanded(child:ListView(children:[for(final m in messages)Align(alignment:m.key?Alignment.centerRight:Alignment.centerLeft,child:Card(child:Padding(padding:const EdgeInsets.all(12),child:SelectableText(m.value))))])),
 if(busy)const LinearProgressIndicator(),
 Row(children:[Expanded(child:TextField(controller:input,maxLength:2000,minLines:1,maxLines:4,decoration:const InputDecoration(hintText:'Ask a question',counterText:''))),IconButton(tooltip:'Send',onPressed:busy?null:send,icon:const Icon(Icons.send))])
 ],
 ]))));
 }
}
