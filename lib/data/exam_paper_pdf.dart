import 'dart:typed_data';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'exam_paper.dart';
import 'paper_math.dart';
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
    pw.Widget node(PaperMathNode n,double size){
      pw.Widget child(int i,[double scale=1])=>node(n.children[i],size*scale);
      switch(n.kind){
        case 'row':return pw.Row(mainAxisSize:pw.MainAxisSize.min,children:[for(final c in n.children)node(c,size)]);
        case 'frac':return pw.Padding(padding:const pw.EdgeInsets.symmetric(horizontal:2),child:pw.Column(mainAxisSize:pw.MainAxisSize.min,children:[
          pw.Container(width:n.width*size,alignment:pw.Alignment.center,padding:const pw.EdgeInsets.symmetric(vertical:1),
            decoration:const pw.BoxDecoration(border:pw.Border(bottom:pw.BorderSide())),child:child(0,.85)),
          pw.Container(width:n.width*size,alignment:pw.Alignment.center,padding:const pw.EdgeInsets.only(top:2),child:child(1,.85)),
        ]));
        case 'sqrt':return pw.Row(mainAxisSize:pw.MainAxisSize.min,crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
          pw.Text('√',style:pw.TextStyle(fontSize:size*1.25)),
          pw.Container(decoration:const pw.BoxDecoration(border:pw.Border(top:pw.BorderSide())),child:child(0)),
        ]);
        case 'sup':case 'sub':return pw.Row(mainAxisSize:pw.MainAxisSize.min,
          crossAxisAlignment:n.kind=='sup'?pw.CrossAxisAlignment.start:pw.CrossAxisAlignment.end,children:[
            child(0),pw.Padding(padding:pw.EdgeInsets.only(top:n.kind=='sub'?size*.65:0,bottom:n.kind=='sup'?size*.65:0),child:child(1,.7)),
          ]);
        default:return pw.Text(n.text,style:pw.TextStyle(fontSize:size));
      }
    }
    pw.Widget formatted(String text)=>pw.Column(crossAxisAlignment:paperRtl(text)?pw.CrossAxisAlignment.end:pw.CrossAxisAlignment.start,children:[
      for(final part in paperMathParts(text))
        if(part.math!=null)pw.Padding(padding:const pw.EdgeInsets.symmetric(vertical:3),child:node(part.math!,12))
        else if(part.text.trim().isNotEmpty)line(part.text.trim()),
    ]);
    pw.Widget instruction(PaperInstructionLine item)=>pw.RichText(
      textDirection:paperRtl(item.spans.map((s)=>s.text).join())?pw.TextDirection.rtl:pw.TextDirection.ltr,
      text:pw.TextSpan(style:const pw.TextStyle(fontSize:11),children:[
        if(item.bullet)pw.TextSpan(text:'•  '),
        for(final s in item.spans)pw.TextSpan(text:s.text,style:pw.TextStyle(fontWeight:s.bold?pw.FontWeight.bold:pw.FontWeight.normal)),
      ]));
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
        if(draft.date.trim().isNotEmpty)line('Date: '+draft.date),
        if(!answerKey)line('Name: _________________________    Roll No: ______________'),
        if(!answerKey)for(final item in paperInstructionLines(draft.instructions))instruction(item),
        pw.SizedBox(height:9),pw.Divider(),
        for(var i=0;i<draft.questions.length;i++)...[
          if(i==0||draft.questions[i-1].type!=draft.questions[i].type)
            pw.Padding(padding:const pw.EdgeInsets.only(top:8,bottom:5),child:line(draft.questions[i].type,strong:true)),
          pw.Padding(padding:const pw.EdgeInsets.only(bottom:10),child:pw.Column(
            crossAxisAlignment:pw.CrossAxisAlignment.stretch,children:[
              pw.Row(mainAxisAlignment:pw.MainAxisAlignment.spaceBetween,children:[line('Q'+(i+1).toString()+'.',strong:true),line('['+draft.questions[i].marks.toString()+' marks]')]),
              formatted(draft.questions[i].text),
              if(!answerKey)for(var j=0;j<draft.questions[i].options.length;j++)
                formatted(String.fromCharCode(65+j)+') '+draft.questions[i].options[j]),
              if(answerKey)formatted(draft.questions[i].answer.isEmpty?'Answer not supplied.':draft.questions[i].answer),
            ])),
        ],
      ]));
    return doc.save();
  }
}
