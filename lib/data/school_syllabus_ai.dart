import 'dart:convert';
import 'dart:io';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;
import 'syllabus_repository.dart';

const aiMaxPages=1000;
const aiMaxPdfBytes=50*1000*1000;
const aiDefaultUrl=String.fromEnvironment('SCHOOL_AI_URL',defaultValue:'https://suffah-school-ai.blog-younas.workers.dev');

/// This checks only the PDF container, not whether pages contain selectable text.
Future<int> validateLocalAiPdf(File file)async{
  final bytes=await file.length();
  if(bytes<5||bytes>aiMaxPdfBytes)throw const FormatException('Choose a PDF up to 50 MB.');
  final input=await file.open();
  try{
    final header=await input.read(bytes<1024?bytes:1024);
    if(!latin1.decode(header).contains('%PDF-'))throw const FormatException('The selected file is not a valid PDF document.');
  }finally{await input.close();}
  return bytes;
}
String aiTopicKey(SyllabusData t)=>[t['chapter'],t['topic']].map((v)=>syllabusText(v).trim().toLowerCase().replaceAll(RegExp(r'\s+'),' ')).join('\u0000');
List<SyllabusData> aiUniqueTopics(Iterable<SyllabusData> generated,Iterable<SyllabusData> existing){
  final seen=existing.map(aiTopicKey).toSet();
  return generated.where((t)=>seen.add(aiTopicKey(t))).toList();
}
List<SyllabusData> validateAiTopics(dynamic raw,SyllabusData year){
  if(raw is! List||raw.length>100)throw const FormatException('The AI returned an invalid topic list.');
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
    final match=RegExp(r'^PDF ([0-9]{1,4})(?:–([0-9]{1,4}))?$').firstMatch(t['pages'] as String);
    if(match==null)throw const FormatException('Invalid AI PDF page references.');
    final start=int.parse(match.group(1)!),end=int.parse(match.group(2)??match.group(1)!);
    if(start<1||end<start||end>aiMaxPages)throw const FormatException('Invalid AI PDF page range.');
    out.add({for(final k in ['chapter','topic','objective','pages','term','due','periods'])k:t[k]});
  }
  return out;
}
class SchoolSyllabusAi {
  SchoolSyllabusAi({FirebaseAuth? auth,http.Client? client}):auth=auth??FirebaseAuth.instance,client=client??http.Client();
  final FirebaseAuth auth;final http.Client client;
  void close()=>client.close();
  Future<({List<SyllabusData> topics,String warning})> generatePdf({
    required SyllabusData base,required SyllabusData year,required String language,required String term,
    required File file,int? first,int? last,void Function(int,int)? onUpload,
  })async{
    final user=auth.currentUser;
    if(user==null)throw StateError('Sign in again.');
    final size=await validateLocalAiPdf(file);
    final token=await user.getIdToken();
    if(token==null||token.isEmpty||auth.currentUser?.uid!=user.uid)throw StateError('Sign in again.');
    final url=Uri.parse(aiDefaultUrl);
    if(url.scheme!='https'||url.host.isEmpty||url.userInfo.isNotEmpty||url.hasQuery||url.hasFragment)throw StateError('Configure an HTTPS school AI endpoint.');
    final endpoint=url.replace(path:'/v2/syllabus/pdf',queryParameters:{
      'classId':syllabusText(base['classId']),'yearId':syllabusText(base['yearId']),'subjectId':syllabusText(base['subjectId']),
      'language':language,'term':term,if(first!=null)'first':first.toString(),if(last!=null)'last':last.toString(),
    });
    final request=http.StreamedRequest('POST',endpoint)..followRedirects=false
      ..contentLength=size
      ..headers.addAll({'Authorization':'Bearer '+token,'Content-Type':'application/pdf','Accept':'application/json'});
    Future<void> upload()async{
      int sent=0;
      try{
        await request.sink.addStream(file.openRead().map((chunk){sent+=chunk.length;onUpload?.call(sent,size);return chunk;}));
      }finally{await request.sink.close();}
    }
    // Begin streaming after send starts consuming the request.
    final res=await (()async{
      final pending=client.send(request);
      final values=await Future.wait<dynamic>([pending,upload()],eagerError:true);
      return http.Response.fromStream(values.first as http.StreamedResponse);
    })().timeout(const Duration(minutes:5),onTimeout:(){client.close();throw StateError('AI processing exceeded five minutes. Try a smaller PDF.');});
    if(auth.currentUser?.uid!=user.uid)throw StateError('Account changed. Open the syllabus again.');
    dynamic payload;
    try{payload=jsonDecode(res.body);}catch(_){throw StateError('School AI Worker is unavailable. Verify deployment and endpoint settings.');}
    if(res.statusCode!=200||payload is! Map){
      throw StateError(payload is Map&&payload['error'] is String?payload['error'] as String:'AI request failed. Check the Worker deployment.');
    }
    final topics=validateAiTopics(payload['topics'],year);
    return (topics:topics,warning:syllabusText(payload['warning']));
  }
}
