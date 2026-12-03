import 'assistant_report.dart';
import 'assistant_cache_page.dart';
import 'assistant_message_text.dart';
import '../data/ai_vault.dart';
import '../data/assistant_chat_service.dart';
import 'package:flutter/services.dart';
import '../data/school_user_service.dart';
import '../data/assistant_query.dart';
import '../data/assistant_download.dart';
import '../data/assistant_cache.dart';
import 'dart:async';
import '../data/assistant_history.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

class AssistantOverlay extends StatefulWidget {
 const AssistantOverlay({super.key,required this.child,required this.navigatorKey});
 final GlobalKey<NavigatorState> navigatorKey;
 final Widget child;
 @override State<AssistantOverlay> createState()=>_AssistantOverlayState();
}
class _AssistantOverlayState extends State<AssistantOverlay> {
 late final authStream=FirebaseAuth.instance.authStateChanges();
 bool opened=false;
 Future<void> open(String uid)async{
 if(opened)return;
 final dialogContext=widget.navigatorKey.currentState?.overlay?.context;
 if(dialogContext==null)return;
 setState(()=>opened=true);
 try{await showDialog<void>(context:dialogContext,barrierDismissible:false,builder:(_)=>AssistantChat(uid:uid));}
 finally{if(mounted)setState(()=>opened=false);}
 }
 @override Widget build(BuildContext context)=>Stack(fit:StackFit.expand,children:[
 widget.child,
 // Hide the launcher without disposing its auth/profile stream subscriptions.
 Positioned(right:16,bottom:16,child:SafeArea(child:Offstage(offstage:opened,child:StreamBuilder<User?>(
 stream:authStream,builder:(context,auth){
 final uid=auth.data?.uid;
 if(uid==null)return const SizedBox.shrink();
 return _AssistantButton(uid:uid,key:ValueKey(uid),onOpen:()=>open(uid));
 })))),
 ]);
}
class _AssistantButton extends StatefulWidget {
 const _AssistantButton({super.key,required this.uid,required this.onOpen});
 final String uid;
 final VoidCallback onOpen;
 @override State<_AssistantButton> createState()=>_AssistantButtonState();
}
class _AssistantButtonState extends State<_AssistantButton>{
 late final profile=FirebaseFirestore.instance.collection('users').doc(widget.uid).snapshots(includeMetadataChanges:true);
 @override Widget build(BuildContext context)=>StreamBuilder<DocumentSnapshot<Map<String,dynamic>>>(
 stream:profile,builder:(context,snapshot){
 final data=snapshot.data?.data();
 final allowed=!snapshot.hasError&&snapshot.data?.metadata.isFromCache==false&&data?['active']==true&&data?['removed']!=true&&
 data!=null&&(data['role']=='owner'?widget.uid==schoolOwnerUid&&accountPermissions(data['permissions'])['ai_assistant']!=false:const ['principal','teacher','parent','examiner','canteen_seller','inventory_manager'].contains(data['role'])&&accountPermissions(data['permissions'])['ai_assistant']==true);
 if(!allowed)return const SizedBox.shrink();
 return Material(type:MaterialType.transparency,child:FloatingActionButton(heroTag:null,onPressed:widget.onOpen,child:const Icon(Icons.smart_toy_outlined,semanticLabel:'Suffah AI assistant')));
 });
}
class AssistantChat extends StatefulWidget {
 const AssistantChat({super.key,required this.uid});
 final String uid;
 @override State<AssistantChat> createState()=>_AssistantChatState();
}
class _AssistantChatState extends State<AssistantChat>{
 final input=TextEditingController();
 final search=TextEditingController();
 final scroll=ScrollController();
 late final service=AssistantChatService(widget.uid);
 bool showHistory=false, failed=false, privateMode=false;
 final privateMessages=<MapEntry<bool,String>>[];
 final privateReports=<int,AssistantReport>{};
 final inlineSecret=TextEditingController();
 Map<String,dynamic>? unlockedSnapshot;
 String? pendingKind,pendingQuestion,shareSummary,shareScope,observedProfile;
 bool retryPending=false;
 List<MapEntry<bool,String>> get visibleMessages=>privateMode?privateMessages:messages;
 void clearPending(){pendingKind=null;pendingQuestion=null;retryPending=false;inlineSecret.clear();}
 void clearPrivate(){unlockedSnapshot=null;privateMessages.clear();privateReports.clear();shareSummary=null;shareScope=null;clearPending();}
 void switchMode(bool next){if(busy)return;setState((){clearPending();if(privateMode!=next)input.clear();privateMode=next;notice=null;});scrollToEnd();}

 void scrollToEnd(){WidgetsBinding.instance.addPostFrameCallback((_) {if(mounted&&scroll.hasClients)scroll.animateTo(scroll.position.maxScrollExtent,duration:const Duration(milliseconds:200),curve:Curves.easeOut);});}

 final messages=<MapEntry<bool,String>>[];
 late final history=AssistantHistory(widget.uid);
 final password=TextEditingController();
 List<Map<String,dynamic>> conversations=[];
 int current=-1;
 bool unlocked=false;
 String? notice;
 StreamSubscription<User?>? authWatch;
 StreamSubscription<DocumentSnapshot<Map<String,dynamic>>>? profileWatch;
 void lockHistory(){history.lock();if(mounted)setState((){clearPrivate();unlocked=false;messages.clear();conversations.clear();current=-1;input.clear();password.clear();search.clear();failed=false;showHistory=false;});}

 @override void initState(){super.initState();authWatch=FirebaseAuth.instance.authStateChanges().listen((u){if(u?.uid!=widget.uid&&mounted){lockHistory();}});profileWatch=FirebaseFirestore.instance.collection('users').doc(widget.uid).snapshots(includeMetadataChanges:true).listen((s){final d=s.data();if(s.metadata.isFromCache)return;if(d!=null){final scope=AssistantDownload(widget.uid).fingerprint(d);if(observedProfile!=null&&scope!=observedProfile&&mounted)setState(()=>clearPrivate());observedProfile=scope;}if(d==null||d['active']!=true||d['removed']==true||(d['role']=='owner'?widget.uid!=schoolOwnerUid||accountPermissions(d['permissions'])['ai_assistant']==false:accountPermissions(d['permissions'])['ai_assistant']!=true)){lockHistory();}},onError:(Object _){lockHistory();});}
 Future<void> unlock()async{
 if(busy)return;final secret=password.text;password.clear();setState(()=>busy=true);
 try{await AssistantDownload(widget.uid).chatAccount();final rows=await history.unlock(secret);if(!mounted||FirebaseAuth.instance.currentUser?.uid!=widget.uid)return;await AssistantDownload(widget.uid).chatAccount();if(!mounted||FirebaseAuth.instance.currentUser?.uid!=widget.uid)return;setState((){conversations=rows;unlocked=true;notice=null;select(rows.isEmpty?-1:rows.length-1);});scrollToEnd();}
 catch(_){if(mounted)setState(()=>notice='Unable to unlock history. Check your passphrase.');}
 finally{if(mounted)setState(()=>busy=false);}
 }
 void select(int index){clearPrivate();privateMode=false;current=index;notice=null;failed=false;showHistory=false;input.clear();messages.clear();if(index>=0){for(final m in (conversations[index]['messages'] as List).whereType<Map>()){messages.add(MapEntry(m['user']==true,m['text'] as String));}}scrollToEnd();}
 Future<void> persist()async{
 if(current<0){if(messages.isEmpty)return;final first=messages.first.value;conversations.add({'title':first.length>48?first.substring(0,48):first,'messages':[]});current=conversations.length-1;}
 conversations[current]['updatedAt']=DateTime.now().toUtc().toIso8601String();
 conversations[current]['messages']=[for(final m in messages){'user':m.key,'text':m.value}];
 await history.save(conversations);
 }
 Future<void> rename(int index)async{
 if(busy||index<0)return;
 String title=conversations[index]['title'] as String;
 final yes=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('Rename conversation'),content:TextFormField(initialValue:title,maxLength:80,autofocus:true,onChanged:(v)=>title=v),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Save'))]));
 if(!mounted||!unlocked||yes!=true||title.trim().isEmpty)return;
 setState(()=>busy=true);
 try{final next=[for(final item in conversations)Map<String,dynamic>.of(item)];next[index]['title']=title.trim();await history.save(next);if(mounted)setState(()=>conversations=next);}catch(_){if(mounted)setState(()=>notice='Could not rename chat.');}finally{if(mounted)setState(()=>busy=false);}
 }
 Future<void> manage(bool all)async{
 if(busy||!unlocked)return;
 final yes=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:Text(all?'Clear all chats?':'Delete this chat?'),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Delete'))]));
 if(!mounted||yes!=true||busy||!unlocked)return;
 setState(()=>busy=true);
 try{final next=List<Map<String,dynamic>>.of(conversations);if(all){next.clear();}else if(current>=0){next.removeAt(current);}await history.save(next);if(mounted)setState((){conversations=next;select(-1);});}catch(_){if(mounted)setState(()=>notice='Could not delete history.');}finally{if(mounted)setState(()=>busy=false);}
 }
 bool busy=false;
 @override void dispose(){authWatch?.cancel();profileWatch?.cancel();history.lock();unlockedSnapshot=null;password.dispose();inlineSecret.dispose();service.close();input.dispose();search.dispose();scroll.dispose();super.dispose();}
 void addPrivate(bool user,String value){privateMessages.add(MapEntry(user,value));}
 Future<void> send({bool retry=false})async{
 final question=retry&&messages.isNotEmpty?messages.last.value:input.text.trim();
 if(!unlocked||busy||pendingKind!=null||question.isEmpty||question.length>2000)return;
 if(retry&&(!failed||messages.isEmpty||!messages.last.key))return;
 final local=!retry&&(AssistantQuery.wantsPrivate(question)||(privateMode&&!AssistantQuery.isGuidanceQuestion(question)));
 if(local&&question.length>500){setState(()=>notice='Private questions must be at most 500 characters.');return;}
 setState((){
 notice=null;failed=false;retryPending=retry;pendingQuestion=question;
 if(local){privateMode=true;pendingKind='local';shareSummary=null;shareScope=null;addPrivate(true,question);}
 else{privateMode=false;pendingKind='cloud';}
 input.clear();
 });
 scrollToEnd();
 }
 Future<void> allowPending()async{
 if(busy||!unlocked||pendingKind==null)return;
 final kind=pendingKind!,question=pendingQuestion??'',retry=retryPending;
 final secret=inlineSecret.text;inlineSecret.clear();
 setState((){busy=true;notice=null;});
 try{
 if(kind=='local'){
 final access=AssistantDownload(widget.uid);
 final account=await access.account();
 final size=await AssistantCache(widget.uid).size();
 if(!mounted||!unlocked||pendingKind!=kind)return;
 if(size==0){
 setState((){clearPending();unlockedSnapshot=null;addPrivate(false,'No school-data cache is downloaded. Use the Data cache settings button below to download the relevant categories and period. Then ask me again.');});scrollToEnd();return;
 }
 var snapshot=unlockedSnapshot;
 if(snapshot==null){
 if(secret.length<12)throw StateError('Enter the cache passphrase used when downloading records (at least 12 characters).');
 snapshot=await access.readValidated(secret);
 }else if(snapshot['scope']!=await access.cacheScope(account)){
 if(mounted)setState(()=>clearPrivate());
 throw StateError('School-data access changed. Download a new cache.');
 }
 if(!mounted||!unlocked||FirebaseAuth.instance.currentUser?.uid!=widget.uid)return;
 if(pendingKind!=kind)return;
 final verified=snapshot;
 Map<String,dynamic>? reportSnapshot;String? category;
 final answer=AssistantQuery.answer(verified,question,onSelection:(data,kind){reportSnapshot=data;category=kind;});
 setState((){
 unlockedSnapshot=verified;clearPending();addPrivate(false,answer);
 if(reportSnapshot!=null&&category!=null){
 final selected=reportSnapshot!;
 privateReports[privateMessages.length-1]=AssistantReport(snapshot:selected,category:category!,summary:answer);
 // Never send raw rows or identities; optional explanation is available to the owner only.
 if(widget.uid==schoolOwnerUid){shareSummary=AssistantQuery.shareableSummary(selected,category!,question,answer);shareScope=shareSummary==null?null:selected['scope'] as String?;}
 }
 });scrollToEnd();return;
 }
 if(widget.uid==schoolOwnerUid&&!AiVault.instance.unlocked){
 if(secret.length<12)throw StateError('Enter your AI configuration passphrase (at least 12 characters).');
 await AiVault.instance.unlock(secret);
 }
 if(!mounted||!unlocked||pendingKind!=kind)return;
 if(kind=='explain'){
 final access=AssistantDownload(widget.uid);
 if(widget.uid!=schoolOwnerUid||shareSummary==null||shareScope!=await access.cacheScope(await access.account()))throw StateError('The report is no longer authorized.');
 final summary=shareSummary!;
 // A new isolated request contains only the displayed aggregate, not private prompts or raw records.
 final answer=await service.reply([MapEntry(true,'Explain this user-approved aggregate school-data summary concisely. Use only these values, do not infer individual records or fabricate numbers.\n'+summary)]);
 if(mounted&&unlocked&&pendingKind==kind){setState((){clearPending();shareSummary=null;shareScope=null;addPrivate(false,answer);});scrollToEnd();}
 return;
 }
 setState((){clearPending();notice=null;if(!retry)messages.add(MapEntry(true,question));});scrollToEnd();
 await persist();
 final answer=await service.reply(List.of(messages));
 if(mounted&&unlocked&&FirebaseAuth.instance.currentUser?.uid==widget.uid){setState(()=>messages.add(MapEntry(false,answer)));await persist();scrollToEnd();}
 }catch(e){
 if(mounted&&unlocked&&FirebaseAuth.instance.currentUser?.uid==widget.uid)setState((){
 notice=e is StateError?e.message.toString():e is TimeoutException?'Request timed out. Try again.':kind=='local'?'Unable to read the cache. Check your passphrase and connection.':'Unable to connect or save history.';
 if(kind=='cloud'&&pendingKind==null){failed=messages.isNotEmpty&&messages.last.key;}
 });
 }finally{if(mounted)setState(()=>busy=false);}
 }
 Future<void> openCacheSettings()async{
 if(busy||!unlocked)return;
 setState(()=>clearPrivate());
 await Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>const AssistantCachePage()));
 if(mounted&&unlocked){setState((){privateMode=true;notice=null;});scrollToEnd();}
 }
 Widget inlineRequest(){
 final theme=Theme.of(context);final kind=pendingKind;
 if(kind==null)return const SizedBox.shrink();
 final local=kind=='local',explain=kind=='explain';
 final needsSecret=local?unlockedSnapshot==null:widget.uid==schoolOwnerUid&&!AiVault.instance.unlocked;
 return Card(color:theme.colorScheme.surfaceContainerHigh,margin:const EdgeInsets.symmetric(vertical:6),child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
 Row(children:[Icon(local?Icons.lock_outline:Icons.verified_user_outlined,size:20),const SizedBox(width:8),Expanded(child:Text(local?'Allow school-data analysis?':explain?'Allow AI to explain this summary?':'Allow AI request?',style:theme.textTheme.titleSmall))]),
 const SizedBox(height:6),
 Text(local?'Only the requested category and period will be analyzed locally.':explain?'Only the aggregate preview below will be sent to your configured provider. No raw records or private chat history.':'Your question and recent general chat history will be sent to the configured provider. Do not include private school information.'),
 if(!local&&!explain)Padding(padding:const EdgeInsets.symmetric(vertical:6),child:Text(pendingQuestion??'',maxLines:2,overflow:TextOverflow.ellipsis)),
 if(explain&&shareSummary!=null)ConstrainedBox(constraints:const BoxConstraints(maxHeight:100),child:SingleChildScrollView(child:SelectableText(shareSummary!))),
 if(needsSecret)Padding(padding:const EdgeInsets.only(top:8),child:TextField(controller:inlineSecret,enabled:!busy,obscureText:true,enableSuggestions:false,autocorrect:false,onSubmitted:(_)=>allowPending(),decoration:InputDecoration(labelText:local?'School-data cache passphrase':'AI configuration passphrase',isDense:true,border:const OutlineInputBorder()))),
 Wrap(alignment:WrapAlignment.end,spacing:8,children:[TextButton(onPressed:busy?null:()=>setState((){if(local)addPrivate(false,'Analysis cancelled.');else if(kind=='cloud'&&!retryPending)input.text=pendingQuestion??'';else if(kind=='cloud'&&retryPending)failed=true;clearPending();notice=null;}),child:const Text('Cancel')),FilledButton(onPressed:busy?null:allowPending,child:Text(local?'Allow analysis':explain?'Allow sharing':'Allow'))])
 ])));
 }
 Widget historyPane(){
 final theme=Theme.of(context);
 final indices=List.generate(conversations.length,(i)=>i)..sort((a,b)=>(conversations[b]['updatedAt']??'').toString().compareTo((conversations[a]['updatedAt']??'').toString()));
 final q=search.text.trim().toLowerCase();
 return ColoredBox(color:theme.colorScheme.surfaceContainerLow,child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
 FilledButton.icon(onPressed:busy?null:()=>setState(()=>select(-1)),icon:const Icon(Icons.add),label:const Text('New chat')),
 const SizedBox(height:12),
 TextField(controller:search,onChanged:(_)=>setState((){}),decoration:const InputDecoration(prefixIcon:Icon(Icons.search),hintText:'Search chats',isDense:true,border:OutlineInputBorder())),
 const SizedBox(height:16),Text('CHAT HISTORY',style:theme.textTheme.labelSmall),
 Expanded(child:ListView(children:[for(final i in indices)if((conversations[i]['title']??'').toString().toLowerCase().contains(q)||(conversations[i]['messages'] as List).any((m)=>m['text'].toString().toLowerCase().contains(q)))ListTile(
 dense:true,selected:current==i,selectedTileColor:theme.colorScheme.secondaryContainer,shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(10)),leading:const Icon(Icons.chat_bubble_outline,size:18),title:Text(conversations[i]['title'].toString(),maxLines:2,overflow:TextOverflow.ellipsis),
 onTap:busy?null:()=>setState(()=>select(i)),trailing:IconButton(tooltip:'Rename chat',onPressed:busy?null:()=>rename(i),icon:const Icon(Icons.edit_outlined,size:16))),
 if(indices.isEmpty)const Padding(padding:EdgeInsets.all(12),child:Text('Your conversations will appear here.'))])),
 OutlinedButton.icon(onPressed:busy||conversations.isEmpty?null:()=>manage(true),icon:const Icon(Icons.delete_sweep_outlined),label:const Text('Clear history')),
 const SizedBox(height:8),Row(children:[Icon(Icons.lock_outline,size:14,color:theme.colorScheme.onSurfaceVariant),const SizedBox(width:6),const Expanded(child:Text('Encrypted on this device',style:TextStyle(fontSize:11)))])
 ])));
 }
 Widget chatPane(){
 final theme=Theme.of(context);
 return Padding(padding:const EdgeInsets.fromLTRB(16,12,16,12),child:Column(children:[
 Row(children:[Expanded(child:Text(privateMode?'Private school data':current<0?'New conversation':conversations[current]['title'].toString(),maxLines:1,overflow:TextOverflow.ellipsis,style:theme.textTheme.titleMedium)),IconButton(tooltip:'Delete conversation',onPressed:busy||current<0?null:()=>manage(false),icon:const Icon(Icons.delete_outline))]),
 Expanded(child:visibleMessages.isEmpty&&pendingKind==null&&!busy?Center(child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
 Icon(Icons.smart_toy_outlined,size:52,color:theme.colorScheme.primary),const SizedBox(height:14),Text('How can I help?',style:theme.textTheme.headlineSmall),
 const Padding(padding:EdgeInsets.symmetric(vertical:10),child:Text('Ask general school questions, or analyze downloaded school records privately.',textAlign:TextAlign.center)),
 Wrap(spacing:8,runSpacing:8,children:[for(final prompt in (privateMode?['Fees this month','Attendance this month','How many students']:['Improve student attendance','Plan a revision timetable','Suggest classroom activities']))ActionChip(label:Text(prompt),onPressed:busy?null:()=>input.text=prompt)])
 ]))):ListView.builder(controller:scroll,itemCount:visibleMessages.length+1,itemBuilder:(context,i){
 if(i==visibleMessages.length)return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
 if(pendingKind!=null)inlineRequest(),
 if(busy)...[const LinearProgressIndicator(),Padding(padding:const EdgeInsets.all(6),child:Text(privateMode?'Analyzing…':'Thinking…'))],
 if(privateMode&&shareSummary!=null&&pendingKind==null&&!busy)Align(alignment:Alignment.centerLeft,child:TextButton.icon(onPressed:(){setState(()=>pendingKind='explain');scrollToEnd();},icon:const Icon(Icons.auto_awesome),label:const Text('Ask AI to explain this summary'))),
 ]);
 final m=visibleMessages[i];
 return Padding(padding:const EdgeInsets.symmetric(vertical:8),child:Row(crossAxisAlignment:CrossAxisAlignment.start,mainAxisAlignment:m.key?MainAxisAlignment.end:MainAxisAlignment.start,children:[
 if(!m.key)...[CircleAvatar(radius:15,backgroundColor:theme.colorScheme.primaryContainer,child:const Icon(Icons.smart_toy_outlined,size:17)),const SizedBox(width:8)],
 Flexible(child:Container(constraints:const BoxConstraints(maxWidth:720),padding:const EdgeInsets.all(14),decoration:BoxDecoration(color:m.key?theme.colorScheme.primaryContainer:theme.colorScheme.surfaceContainerHighest,borderRadius:BorderRadius.circular(16)),child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
 Text(m.key?'You':privateMode?'Private assistant':'Suffah AI',style:theme.textTheme.labelSmall),const SizedBox(height:6),if(m.key)SelectableText(m.value) else if(privateMode&&privateReports.containsKey(i))privateReports[i]! else AssistantMessageText(m.value),
 if(!m.key)Align(alignment:Alignment.centerRight,child:IconButton(tooltip:'Copy answer',visualDensity:VisualDensity.compact,onPressed:()=>Clipboard.setData(ClipboardData(text:m.value)),icon:const Icon(Icons.copy,size:16)))
 ])))
 ]));
 })),
 if(notice!=null)Padding(padding:const EdgeInsets.symmetric(vertical:6),child:Row(children:[Expanded(child:Text(notice!,style:TextStyle(color:theme.colorScheme.error))),if(failed&&!privateMode)TextButton(onPressed:busy?null:()=>send(retry:true),child:const Text('Retry'))])),

 Wrap(spacing:8,runSpacing:4,children:[
 ChoiceChip(label:const Text('General AI'),selected:!privateMode,onSelected:busy?null:(_)=>switchMode(false)),
 ChoiceChip(label:const Text('Private school data'),avatar:const Icon(Icons.lock_outline,size:16),selected:privateMode,onSelected:busy?null:(_)=>switchMode(true)),
 if(privateMode)TextButton.icon(onPressed:busy?null:openCacheSettings,icon:const Icon(Icons.storage),label:const Text('Data cache settings')),
 if(privateMode&&unlockedSnapshot!=null)TextButton.icon(onPressed:busy?null:()=>setState(()=>clearPrivate()),icon:const Icon(Icons.lock_outline),label:const Text('Lock school data'))
 ]),
 if(privateMode)const Align(alignment:Alignment.centerLeft,child:Padding(padding:EdgeInsets.only(bottom:6),child:Text('Private results are session-only. Sharing requires approval.',style:TextStyle(fontSize:11)))),
 Container(padding:const EdgeInsets.all(8),decoration:BoxDecoration(border:Border.all(color:theme.colorScheme.outlineVariant),borderRadius:BorderRadius.circular(20)),child:Row(crossAxisAlignment:CrossAxisAlignment.end,children:[
 Expanded(child:TextField(controller:input,enabled:!busy&&pendingKind==null,maxLength:2000,minLines:1,maxLines:4,decoration:InputDecoration(hintText:privateMode?'Ask about cached school records…':'Message Suffah AI…',counterText:'',border:InputBorder.none,contentPadding:const EdgeInsets.all(8)))),
 IconButton.filled(tooltip:'Send message',onPressed:busy||pendingKind!=null?null:()=>send(),icon:const Icon(Icons.arrow_upward))
 ])),const SizedBox(height:6),Text('AI can make mistakes. Verify important information.',style:theme.textTheme.labelSmall)
 ]));
 }
 @override Widget build(BuildContext context){
 final size=MediaQuery.sizeOf(context);final wide=size.width>=850;
 final theme=Theme.of(context);
 return PopScope(canPop:!busy,child:Dialog(insetPadding:EdgeInsets.all(wide?24:8),clipBehavior:Clip.antiAlias,child:SizedBox(width:wide?1050:size.width,height:size.height*.86,child:Column(children:[
 Padding(padding:const EdgeInsets.symmetric(horizontal:12,vertical:8),child:Row(children:[
 if(unlocked&&!wide)IconButton(tooltip:'Chat history',onPressed:busy?null:()=>setState(()=>showHistory=!showHistory),icon:Icon(showHistory?Icons.arrow_back:Icons.menu)),
 CircleAvatar(backgroundColor:theme.colorScheme.primaryContainer,child:const Icon(Icons.smart_toy_outlined)),
 const SizedBox(width:10),const Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('Suffah AI Assistant',style:TextStyle(fontWeight:FontWeight.bold)),Text('General chat · private local history',style:TextStyle(fontSize:11))])),
 if(unlocked)IconButton(tooltip:'Lock chat history',onPressed:busy?null:lockHistory,icon:const Icon(Icons.lock_outline)),
 if(unlocked&&wide)IconButton(tooltip:'New chat',onPressed:busy?null:()=>setState(()=>select(-1)),icon:const Icon(Icons.add_comment_outlined)),
 IconButton(tooltip:'Close',onPressed:busy?null:()=>Navigator.pop(context),icon:const Icon(Icons.close))
 ])),const Divider(height:1),
 Expanded(child:!unlocked?Center(child:SingleChildScrollView(padding:const EdgeInsets.all(24),child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:380),child:Column(mainAxisSize:MainAxisSize.min,children:[
 Icon(Icons.lock_outline,size:42,color:theme.colorScheme.primary),const SizedBox(height:12),Text('Unlock chat history',style:theme.textTheme.headlineSmall),
 const SizedBox(height:8),const Text('Your conversations are encrypted on this device. On first use, choose a passphrase of at least 12 characters.',textAlign:TextAlign.center),
 const SizedBox(height:20),TextField(controller:password,obscureText:true,enabled:!busy,enableSuggestions:false,autocorrect:false,onSubmitted:(_)=>unlock(),decoration:const InputDecoration(labelText:'History passphrase',border:OutlineInputBorder())),
 const SizedBox(height:12),if(notice!=null)Text(notice!,style:TextStyle(color:theme.colorScheme.error)),
 if(busy)const LinearProgressIndicator() else SizedBox(width:double.infinity,child:FilledButton(onPressed:unlock,child:const Text('Unlock')))
 ])))):wide?Row(children:[SizedBox(width:275,child:historyPane()),const VerticalDivider(width:1),Expanded(child:chatPane())]):showHistory?historyPane():chatPane())
 ]))));
 }
}
