import 'dart:convert';
import 'paper_math.dart';

const paperQuestionTypes = ['MCQ','Fill in the blanks','True / false','Short question','Long question','Matching','Mathematics','Numerical','Comprehension','Translation','Diagram-based','Custom'];
const paperLanguages = ['English','Urdu','Arabic','Bilingual'];
const paperFileLimit = 10 * 1024 * 1024;

/// Reject misleading file extensions before transmitting source bytes.
bool validPaperAttachment(List<int> bytes,String? mime){
  bool starts(List<int> sig)=>bytes.length>=sig.length&&
    List.generate(sig.length,(i)=>bytes[i]==sig[i]).every((v)=>v);
  if(mime=='application/pdf'){
    final header=latin1.decode(bytes.take(1024).toList());
    return header.contains('%PDF-');
  }
  if(mime=='image/png')return starts([137,80,78,71,13,10,26,10]);
  if(mime=='image/jpeg')return starts([255,216,255]);
  return false;
}
bool canCreateExamPaper(String role) => const ['owner','principal','teacher'].contains(role);
bool paperRtl(String text) => RegExp(r'[\u0600-\u06ff\u0750-\u077f\u08a0-\u08ff]').hasMatch(text);

String _field(dynamic value, int max, {bool required = false}) {
  if (value is! String || value.length > max || (required && value.trim().isEmpty)) {
    throw const FormatException('Invalid or overly long paper text.');
  }
  return value.trim();
}

class PaperQuestion {
  PaperQuestion({required this.type, required this.text, required this.marks,
    this.options = const [], this.answer = ''});
  final String type, text, answer;
  final int marks;
  final List<String> options;
  factory PaperQuestion.fromJson(dynamic raw) {
    if (raw is! Map || !paperQuestionTypes.contains(raw['type']) ||
        raw['marks'] is! int || raw['marks'] < 1 || raw['marks'] > 100) {
      throw const FormatException('Invalid question type or marks (1–100).');
    }
    final options = raw['options'] ?? [];
    if (options is! List || options.length > 8) {
      throw const FormatException('Use at most eight options.');
    }
    final values = options.map((v) => _field(v, 300, required:true)).toList();
    if (raw['type'] == 'MCQ' && (values.length < 2 || values.toSet().length != values.length)) {
      throw const FormatException('MCQs require at least two distinct options.');
    }
    final text=_field(raw['text'],1800,required:true);
    final answer=_field(raw['answer']??'',1200);
    for(final value in [text,...values,answer]){paperMathParts(value);}
    return PaperQuestion(type:raw['type'] as String,text:text,marks:raw['marks'] as int,options:List.unmodifiable(values),answer:answer);
  }
  Map<String,dynamic> toJson()=>{'type':type,'text':text,'marks':marks,'options':options,'answer':answer};
}

class PaperReply {
  const PaperReply(this.message,this.questions);
  final String message;
  final List<PaperQuestion> questions;
  factory PaperReply.parse(String text) {
    if (text.length > 200000) throw const FormatException('AI response is too large.');
    var body = text.trim();
    final fence = String.fromCharCodes([96,96,96]);
    if (body.startsWith(fence) && body.endsWith(fence)) {
      final line=body.indexOf('\n');
      if(line<0) throw const FormatException('Invalid AI JSON.');
      body=body.substring(line+1,body.length-3).trim();
    }
    final raw=jsonDecode(body);
    if(raw is! Map || raw['questions'] is! List || raw['questions'].length>30) {
      throw const FormatException('Expected a message and up to 30 questions.');
    }
    return PaperReply(_field(raw['message'],6000,required:true),
      (raw['questions'] as List).map(PaperQuestion.fromJson).toList());
  }
  Map<String,dynamic> toJson()=>{'message':message,'questions':questions.map((q)=>q.toJson()).toList()};
}

class PaperDraft {
  PaperDraft({this.title='Examination',this.className='',this.subject='',this.language='English',
    this.duration='',this.instructions='',this.date='',List<PaperQuestion>? questions})
    : questions=questions??[];
  final String title,className,subject,language,duration,instructions,date;
  final List<PaperQuestion> questions;
  int get totalMarks=>questions.fold(0,(total,q)=>total+q.marks);
  Map<String,dynamic> toJson()=>{'version':1,'title':title,'className':className,'subject':subject,
    'language':language,'duration':duration,'instructions':instructions,'date':date,'questions':questions.map((q)=>q.toJson()).toList()};
  factory PaperDraft.parse(String text) {
    if(text.length>1000000) throw const FormatException('Draft exceeds the 1 MB text limit.');
    final raw=jsonDecode(text);
    if(raw is! Map||raw['version']!=1||raw['questions'] is! List||raw['questions'].length>200||
      !paperLanguages.contains(raw['language'])) throw const FormatException('Invalid paper draft.');
    return PaperDraft(title:_field(raw['title'],160),className:_field(raw['className'],100),
      subject:_field(raw['subject'],100),language:raw['language'] as String,
      duration:_field(raw['duration'],100),instructions:_field(raw['instructions'],1800),date:_field(raw['date']??'',30),
      questions:(raw['questions'] as List).map(PaperQuestion.fromJson).toList());
  }
}
