import 'dart:typed_data';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'exam_paper.dart';
import 'school_print_identity.dart';

class ExamPaperPdf {
  static Future<Uint8List> build(PaperDraft draft,{bool answerKey=false})async{
    if(draft.questions.isEmpty) throw const FormatException('Add at least one question.');
    if(draft.title.trim().isEmpty||draft.className.trim().isEmpty||draft.subject.trim().isEmpty) {
      throw const FormatException('Enter examination title, class and subject.');
    }
    final regular=pw.Font.ttf(await rootBundle.load('assets/fonts/NotoSans-Regular.ttf'));
    final bold=pw.Font.ttf(await rootBundle.load('assets/fonts/NotoSans-Bold.ttf'));
    final arabic=pw.Font.ttf(await rootBundle.load('assets/fonts/NotoSansArabic-Regular.ttf'));
    final icon=await rootBundle.load('assets/icon/app_icon.png');
    final logo=pw.MemoryImage(icon.buffer.asUint8List(icon.offsetInBytes,icon.lengthInBytes));
    final doc=pw.Document(theme:pw.ThemeData.withFont(base:regular,bold:bold,fontFallback:[arabic]));
    pw.Widget line(String text,{double size=11,bool strong=false})=>pw.Text(text,
      textDirection:paperRtl(text)?pw.TextDirection.rtl:pw.TextDirection.ltr,
      textAlign:paperRtl(text)?pw.TextAlign.right:pw.TextAlign.left,
      style:pw.TextStyle(fontSize:size,fontWeight:strong?pw.FontWeight.bold:pw.FontWeight.normal));
    doc.addPage(pw.MultiPage(pageFormat:PdfPageFormat.a4,margin:const pw.EdgeInsets.all(36),maxPages:100,
      header:(_)=>pw.Column(children:[
        pw.Row(children:[pw.Image(logo,width:44,height:44),pw.SizedBox(width:12),pw.Expanded(child:pw.Column(
          crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
            line(SchoolPrintIdentity.name,size:17,strong:true),
            line(SchoolPrintIdentity.address+' | '+SchoolPrintIdentity.phones,size:8),
            line(SchoolPrintIdentity.email,size:8),
            line(draft.title+(answerKey?' — Answer key':''),size:13,strong:true),
          ]))]),
        pw.Divider(),pw.SizedBox(height:5),
      ]),
      footer:(c)=>pw.Align(alignment:pw.Alignment.centerRight,child:line('Page '+c.pageNumber.toString()+' of '+c.pagesCount.toString(),size:8)),
      build:(_)=>[
        line('Class: '+draft.className+'    Subject: '+draft.subject,strong:true),
        line('Total marks: '+draft.totalMarks.toString()+(draft.duration.trim().isEmpty?'':'    Time: '+draft.duration)),
        if(!answerKey)line('Name: _________________________    Roll No: ______________'),
        if(!answerKey&&draft.instructions.trim().isNotEmpty)line(draft.instructions),
        pw.SizedBox(height:9),pw.Divider(),
        for(var i=0;i<draft.questions.length;i++)...[
          if(i==0||draft.questions[i-1].type!=draft.questions[i].type)
            pw.Padding(padding:const pw.EdgeInsets.only(top:8,bottom:5),child:line(draft.questions[i].type,strong:true)),
          pw.Padding(padding:const pw.EdgeInsets.only(bottom:10),child:pw.Column(
            crossAxisAlignment:pw.CrossAxisAlignment.stretch,children:[
              line('Q'+(i+1).toString()+'.  '+draft.questions[i].text+'  ['+draft.questions[i].marks.toString()+']'),
              if(!answerKey)for(var j=0;j<draft.questions[i].options.length;j++)
                line(String.fromCharCode(65+j)+') '+draft.questions[i].options[j]),
              if(answerKey)line(draft.questions[i].answer.isEmpty?'Answer not supplied.':draft.questions[i].answer),
            ])),
        ],
      ]));
    return doc.save();
  }
}
