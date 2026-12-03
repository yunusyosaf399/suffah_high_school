import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

class AssistantOverlay extends StatelessWidget {
 const AssistantOverlay({super.key,required this.child});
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
 data?['permissions'] is Map&&(data!['permissions'] as Map)['ai_assistant']==true&&
 const ['owner','principal','teacher','parent','examiner','canteen_seller','inventory_manager'].contains(data['role']);
 return Stack(children:[child,if(allowed)Positioned(right:16,bottom:16,child:SafeArea(child:FloatingActionButton(
 heroTag:null,tooltip:'Suffah AI assistant',onPressed:()=>showDialog<void>(context:context,builder:(_)=>AssistantChat(uid:uid)),child:const Icon(Icons.smart_toy_outlined))))]);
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
 final client=http.Client();
 bool busy=false;
 static const endpoint=String.fromEnvironment('SCHOOL_AI_ASSISTANT_URL');
 @override void dispose(){client.close();input.dispose();super.dispose();}
 Future<void> send()async{
 final question=input.text.trim();if(busy||question.isEmpty||question.length>2000)return;
 final consent=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('Send to AI provider?'),content:const Text('Your question will be sent to the school Gemini gateway. Do not include student names, IDs, financial details or other private information.'),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Send'))]));
 if(!mounted||consent!=true||busy)return;
 setState((){busy=true;messages.add(MapEntry(true,question));input.clear();});
 try{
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
 if(mounted&&FirebaseAuth.instance.currentUser?.uid==widget.uid)setState(()=>messages.add(MapEntry(false,answer)));
 }catch(e){if(mounted&&FirebaseAuth.instance.currentUser?.uid==widget.uid)setState(()=>messages.add(MapEntry(false,e is StateError?e.message.toString():'Unable to connect to the assistant.')));}
 finally{if(mounted)setState(()=>busy=false);}
 }
 @override Widget build(BuildContext context){
 final size=MediaQuery.sizeOf(context);final wide=size.width>=800;
 return Dialog(alignment:wide?Alignment.centerRight:Alignment.bottomCenter,insetPadding:const EdgeInsets.all(12),child:SizedBox(width:wide?440:size.width,height:size.height*.82,child:Padding(padding:const EdgeInsets.all(16),child:Column(children:[
 Row(children:[const Icon(Icons.smart_toy_outlined),const SizedBox(width:8),const Expanded(child:Text('Suffah AI Assistant')),IconButton(onPressed:()=>Navigator.pop(context),icon:const Icon(Icons.close))]),
 const Text('General guidance only. School-record access is not yet available.'),
 const Divider(),
 Expanded(child:ListView(children:[for(final m in messages)Align(alignment:m.key?Alignment.centerRight:Alignment.centerLeft,child:Card(child:Padding(padding:const EdgeInsets.all(12),child:SelectableText(m.value))))])),
 if(busy)const LinearProgressIndicator(),
 Row(children:[Expanded(child:TextField(controller:input,maxLength:2000,minLines:1,maxLines:4,decoration:const InputDecoration(hintText:'Ask a question',counterText:''))),IconButton(tooltip:'Send',onPressed:busy?null:send,icon:const Icon(Icons.send))])
 ])))));
 }
}
