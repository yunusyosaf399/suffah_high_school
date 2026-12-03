import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:suffah_high_school/data/exam_paper.dart';
import 'package:suffah_high_school/data/exam_paper_pdf.dart';
import 'package:suffah_high_school/data/paper_math.dart';

void main(){
  TestWidgetsFlutterBinding.ensureInitialized();
  final mcq={'type':'MCQ','text':'2² = ?','marks':1,'options':['2','4'],'answer':'4'};
  test('Only authorized school roles get paper creator',(){
    for(final role in ['owner','principal','teacher']){expect(canCreateExamPaper(role),isTrue);}
    for(final role in ['parent','student','examiner','']){expect(canCreateExamPaper(role),isFalse);}
  });
  test('AI suggestions validate before entering bank',(){
    final reply=PaperReply.parse(jsonEncode({'message':'Review','questions':[mcq]}));
    expect(reply.questions.single.marks,1);
    expect(()=>PaperQuestion.fromJson({...mcq,'options':['4','4']}),throwsFormatException);
    expect(()=>PaperQuestion.fromJson({...mcq,'marks':-1}),throwsFormatException);
    expect(()=>PaperReply.parse('not json'),throwsFormatException);
  });
  test('Source file signatures must match declared type',(){
    expect(validPaperAttachment(utf8.encode('%PDF-1.7'),'application/pdf'),isTrue);
    expect(validPaperAttachment(utf8.encode('not pdf'),'application/pdf'),isFalse);
    expect(validPaperAttachment([137,80,78,71,13,10,26,10],'image/png'),isTrue);
    expect(validPaperAttachment([255,216,255],'image/jpeg'),isTrue);
    expect(validPaperAttachment([255,216,255],'image/png'),isFalse);
  });
  test('Math uses structured fraction, root and script layout',(){
    final parts=paperMathParts(r'Solve \(\frac{x^{2}}{\sqrt{4}}\)');
    final fraction=parts.last.math!.children.single;
    expect(fraction.kind,'frac');
    expect(fraction.children[0].children.single.kind,'sup');
    expect(fraction.children[1].children.single.kind,'sqrt');
    expect(()=>parsePaperMath(r'\frac{a}'),throwsFormatException);
    expect(()=>parsePaperMath(r'\unknown{x}'),throwsFormatException);
  });
  test('Instruction bullets and bold spans',(){
    final item=paperInstructionLines('- Answer **five** questions.').single;
    expect(item.bullet,isTrue);
    expect(item.spans[1].text,'five');
    expect(item.spans[1].bold,isTrue);
  });
  test('Draft round trip and total marks',(){
    final draft=PaperDraft(title:'Midterm',className:'9',subject:'Math',language:'Urdu',
      questions:[PaperQuestion.fromJson(mcq),PaperQuestion(type:'Short question',text:'سوال لکھیں',marks:3)]);
    final restored=PaperDraft.parse(jsonEncode(draft.toJson()));
    expect(restored.totalMarks,4);
    expect(paperRtl(restored.questions.last.text),isTrue);
    expect(restored.duration,isEmpty);
  });
  test('PDF and separate answer key generate',()async{
    final draft=PaperDraft(title:'Midterm',className:'9',subject:'Math',
      date:'2026-12-03',instructions:'- Answer **all** questions.',
      questions:[PaperQuestion.fromJson(mcq),PaperQuestion(type:'Short question',text:'سوال لکھیں۔',marks:3),
        PaperQuestion(type:'Mathematics',text:r'Solve \(\frac{x^2}{\sqrt{4}}\)',marks:5)]);
    final paper=await ExamPaperPdf.build(draft);
    final key=await ExamPaperPdf.build(draft,answerKey:true);
    expect(ascii.decode(paper.take(4).toList()),'%PDF');
    expect(ascii.decode(key.take(4).toList()),'%PDF');
    expect(paper,isNot(orderedEquals(key)));
  });
}
