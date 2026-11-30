import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;
import 'syllabus_repository.dart';

const aiMaxBatchChars=14000;
const aiMaxBatches=8;
const aiMaxPages=120;
const aiMaxPdfBytes=50*1024*1024;
const aiDefaultUrl=String.fromEnvironment('SCHOOL_AI_URL',defaultValue:'https://suffah-school-ai.blog-younas.workers.dev');

/// Page-labelled chunks, never silently truncate or discard text.
List<List<SyllabusData>> aiBookBatches(List<SyllabusData> pages){
  final batches=<List<SyllabusData>>[];
  var batch=<SyllabusData>[],size=0;
  void flush(){
    if(batch.isNotEmpty)batches.add(batch);
    batch=<SyllabusData>[];size=0;
    if(batches.length>aiMaxBatches)throw const FormatException('This selection contains too much text for one generation. Choose a smaller page range, then append the next range.');
  }
  for(final p in pages){
    final text=syllabusText(p['text']).trim();
    if(text.isEmpty)continue;
    // Prefer whole pages in each prompt; split only exceptionally long pages.
    if(text.length<=aiMaxBatchChars&&size+text.length>aiMaxBatchChars)flush();
    final runes=text.runes.toList();
    var offset=0;
    while(offset<runes.length){
      if(size>=aiMaxBatchChars||batch.length>=30)flush();
      final part=StringBuffer();
      var length=0;
      while(offset<runes.length){
        final cp=runes[offset],units=cp>0xffff?2:1;
        if(size+length+units>aiMaxBatchChars)break;
        part.writeCharCode(cp);length+=units;offset++;
      }
      if(length==0){flush();continue;}
      final value=part.toString();
      if(value.trim().isNotEmpty)batch.add({'page':p['page'],'text':value});
      size+=length;
    }
  }
  flush();
  return batches;
}
String aiTopicKey(SyllabusData t)=>[t['chapter'],t['topic']].map((v)=>syllabusText(v).trim().toLowerCase().replaceAll(RegExp(r'\s+'),' ')).join('\u0000');
List<SyllabusData> aiUniqueTopics(Iterable<SyllabusData> generated,Iterable<SyllabusData> existing){
  final seen=existing.map(aiTopicKey).toSet();
  return generated.where((t)=>seen.add(aiTopicKey(t))).toList();
}
List<SyllabusData> validateAiTopics(dynamic raw,SyllabusData year){
  if(raw is! List||raw.length>12)throw const FormatException('The AI returned an invalid topic list.');
  final terms=(year['terms'] as List? ?? []);
  final out=<SyllabusData>[];
  for(final item in raw){
    if(item is! Map)throw const FormatException('Invalid AI topic.');
    final t=Map<String,dynamic>.from(item);
    for(final k in ['chapter','topic','objective','pages','term','due']){
      if(t[k] is! String||(t[k] as String).length>500)throw const FormatException('Invalid AI topic fields.');
    }
    if((t['chapter'] as String).trim().isEmpty||(t['topic'] as String).trim().isEmpty||t['periods'] is! int||
      (t['periods'] as int)<1||(t['periods'] as int)>300||t['due']!=''||(t['term']!=''&&!terms.contains(t['term']))){
      throw const FormatException('Invalid AI topic periods, term or date.');
    }
    out.add({for(final k in ['chapter','topic','objective','pages','term','due','periods'])k:t[k]});
  }
  return out;
}
class SchoolSyllabusAi {
  SchoolSyllabusAi({FirebaseAuth? auth,http.Client? client}):auth=auth??FirebaseAuth.instance,client=client??http.Client();
  final FirebaseAuth auth;final http.Client client;
  void close()=>client.close();
  Future<List<SyllabusData>> generate({required SyllabusData base,required SyllabusData year,required String language,required String term,required List<SyllabusData> pages})async{
    final user=auth.currentUser;
    if(user==null)throw StateError('Sign in again.');
    final token=await user.getIdToken();
    if(token==null||token.isEmpty||auth.currentUser?.uid!=user.uid)throw StateError('Sign in again.');
    final url=Uri.parse(aiDefaultUrl);
    if(url.scheme!='https'||url.host.isEmpty||url.userInfo.isNotEmpty||url.hasQuery||url.hasFragment)throw StateError('Configure an HTTPS school AI endpoint.');
    final endpoint=url.replace(path:'/v1/syllabus/generate');
    final request=http.Request('POST',endpoint)..followRedirects=false
      ..headers.addAll({'Authorization':'Bearer '+token,'Content-Type':'application/json','Accept':'application/json'})
      ..body=jsonEncode({'classId':base['classId'],'yearId':base['yearId'],'subjectId':base['subjectId'],'language':language,'term':term,'pages':pages});
    final res=await (()async=>http.Response.fromStream(await client.send(request)))().timeout(const Duration(seconds:120));
    if(auth.currentUser?.uid!=user.uid)throw StateError('Account changed. Open the syllabus again.');
    dynamic payload;
    try{payload=jsonDecode(res.body);}catch(_){throw StateError('School AI Worker is unavailable. Verify deployment and endpoint settings.');}
    if(res.statusCode!=200||payload is! Map){
      throw StateError(payload is Map&&payload['error'] is String?payload['error'] as String:'AI request failed. Check the Worker deployment.');
    }
    return validateAiTopics(payload['topics'],year);
  }
}
