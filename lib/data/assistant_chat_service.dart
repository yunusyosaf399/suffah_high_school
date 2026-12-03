import 'dart:async';
import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;
import 'ai_vault.dart';
import 'assistant_download.dart';
import 'school_user_service.dart';

class AssistantChatService {
 AssistantChatService(this.uid,{http.Client? client}):client=client??http.Client();
 final String uid;
 final http.Client client;
 static const endpoint=String.fromEnvironment('SCHOOL_AI_ASSISTANT_URL',defaultValue:'https://suffah-school-ai-assistant.blog-younas.workers.dev/v1/assistant/chat');
 static const instruction='You are Suffah High School assistant. Respond in the user language in clear text. You have no school records or tools. Never invent marks, fees or attendance, request private identifiers, or claim to perform actions. For school records direct users to private local analysis.';
 void close()=>client.close();
 static List<Map<String,String>> contextTurns(List<MapEntry<bool,String>> messages){
 final result=<Map<String,String>>[];
 int chars=0;
 for(final m in messages.reversed.take(12)){
 if(m.value.isEmpty||m.value.length>4000||chars+m.value.length>10000)break;
 chars+=m.value.length;
 result.insert(0,{'role':m.key?'user':'assistant','text':m.value});
 }
 while(result.isNotEmpty&&result.first['role']!='user'){result.removeAt(0);}
 return result;
 }
 Future<Map<String,dynamic>> _post(Uri uri,Map<String,String> headers,Map<String,dynamic> body)async{
 final request=http.Request('POST',uri)..followRedirects=false..headers.addAll({'Content-Type':'application/json',...headers})..body=jsonEncode(body);
 final response=await (()async=>http.Response.fromStream(await client.send(request)))().timeout(const Duration(seconds:60));
 if(response.statusCode!=200){
 final advice=switch(response.statusCode){401=>'Check your API key or sign in again.',403=>'Check provider permissions or assistant access.',404=>'Check the model ID or gateway URL.',429=>'Rate limit or quota reached. Try again later.',503=>'AI service is not configured or unavailable.',_=>'Check provider availability and billing.'};
 throw StateError('AI request failed (HTTP '+response.statusCode.toString()+'). '+advice);
 }
 final data=jsonDecode(response.body);
 if(data is! Map<String,dynamic>)throw StateError('Invalid AI response.');
 return data;
 }
 Future<String> reply(List<MapEntry<bool,String>> messages)async{
 final access=AssistantDownload(uid);
 final before=await access.chatAccount();
 final turns=contextTurns(messages);
 if(turns.isEmpty||turns.last['role']!='user')throw StateError('Enter a question first.');
 String answer;
 if(uid==schoolOwnerUid&&before['role']=='owner'){
 final vault=AiVault.instance;
 if(!vault.unlocked)throw StateError('Unlock the API vault in Settings → AI Configuration first.');
 final epoch=vault.sessionEpoch,settings=vault.data;
 final candidates=settings.fallback?settings.candidates():settings.candidates().where((c)=>c.provider==settings.primary);
 if(candidates.isEmpty)throw StateError('No eligible AI provider. '+(aiProviders[settings.primary]??settings.primary)+': '+(settings.blockedReason(settings.primary)??'Check enabled model and fallback preferences')+'. Open AI Configuration.');
 String? result,failure;
 for(final c in candidates){
 if(!vault.unlocked||vault.sessionEpoch!=epoch)throw StateError('AI vault locked.');
 try{
 result=await _provider(c,turns);
 if(!vault.unlocked||vault.sessionEpoch!=epoch)throw StateError('AI vault locked.');
 unawaited(vault.recordUsage(c.provider,c.model,true));break;
 }catch(e){
 if(!vault.unlocked||vault.sessionEpoch!=epoch)rethrow;
 unawaited(vault.recordUsage(c.provider,c.model,false));
 failure=aiProviders[c.provider]!+': '+(e is StateError?e.message.toString():e is TimeoutException?'Request timed out.':'Connection failed.');
 }
 }
 if(result==null)throw StateError(failure??'No AI reply.');
 answer=result;
 }else{
 final uri=Uri.tryParse(endpoint);
 if(uri==null||uri.scheme!='https'||uri.host.isEmpty||uri.userInfo.isNotEmpty||uri.path!='/v1/assistant/chat'||uri.hasQuery||uri.hasFragment)throw StateError('School AI gateway is not configured in this build.');
 final user=FirebaseAuth.instance.currentUser;
 if(user?.uid!=uid)throw StateError('Sign in again.');
 final token=await user!.getIdToken();
 if(token==null||token.isEmpty)throw StateError('Sign in again.');
 final data=await _post(uri,{'Authorization':'Bearer '+token},{'question':turns.last['text'],'history':turns.take(turns.length-1).toList()});
 answer=_nonempty(data['answer']);
 }
 if(access.fingerprint(before)!=access.fingerprint(await access.chatAccount()))throw StateError('Access changed. Sign in again.');
 return answer;
 }
 String _nonempty(dynamic value){
 if(value is! String||value.trim().isEmpty)throw StateError('AI returned no text. Try a shorter question.');
 return value.trim();
 }
 Future<String> _provider(AiProviderConfig c,List<Map<String,String>> turns)async{
 if(c.provider=='gemini'){
 final data=await _post(Uri.https('generativelanguage.googleapis.com','/v1beta/models/'+c.model+':generateContent'),{'x-goog-api-key':c.key},{
 'systemInstruction':{'parts':[{'text':instruction}]},
 'contents':[for(final t in turns){'role':t['role']=='assistant'?'model':'user','parts':[{'text':t['text']}]}],
 'generationConfig':{'maxOutputTokens':4096},
 });
 final candidates=data['candidates'];
 if(candidates is! List||candidates.isEmpty)throw StateError('Gemini returned no candidate.');
 final parts=(candidates.first['content']?['parts'] as List?)??[];
 return _nonempty(parts.whereType<Map>().where((p)=>p['thought']!=true&&p['text'] is String).map((p)=>p['text']).join());
 }
 final auth={'Authorization':'Bearer '+c.key};
 if(c.provider=='openai'){
 final data=await _post(Uri.parse('https://api.openai.com/v1/responses'),auth,{'model':c.model,'store':false,'instructions':instruction,'max_output_tokens':4096,'input':[for(final t in turns){'role':t['role'],'content':t['text']}]});
 return _nonempty([for(final item in (data['output'] as List? ?? []).whereType<Map>())if(item['type']=='message')for(final p in (item['content'] as List? ?? []).whereType<Map>())if(p['type']=='output_text')p['text']].join());
 }
 final url=switch(c.provider){
 'openrouter'=>'https://openrouter.ai/api/v1/chat/completions',
 'groq'=>'https://api.groq.com/openai/v1/chat/completions',
 'mistral'=>'https://api.mistral.ai/v1/chat/completions',
 'deepseek'=>'https://api.deepseek.com/chat/completions',
 _=>throw StateError('Unsupported AI provider.'),
 };
 final data=await _post(Uri.parse(url),auth,{'model':c.model,if(c.provider=='groq')'max_completion_tokens':4096 else 'max_tokens':4096,if(c.provider=='openrouter')'provider':{'allow_fallbacks':false},'messages':[{'role':'system','content':instruction},for(final t in turns){'role':t['role'],'content':t['text']}]});
 final choices=data['choices'];
 if(choices is! List||choices.isEmpty)throw StateError('AI returned no completion.');
 final message=choices.first['message'];
 return _nonempty(message is Map?message['content']:null);
 }
}
