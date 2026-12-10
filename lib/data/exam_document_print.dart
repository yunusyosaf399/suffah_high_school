import 'dart:typed_data';
import 'package:flutter/foundation.dart' show compute;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'exam_documents_repository.dart';
import 'school_print_assets.dart';
import 'school_print_identity.dart';

typedef _Assets=({ByteData regular,ByteData bold,ByteData arabic,ByteData icon});
typedef _Job=({ExamDocumentKind kind,ExamDocumentData data,_Assets assets});

class ExamDocumentPrint {
  static const navy=PdfColor.fromInt(0xff193354);
  static const line=PdfColor.fromInt(0xffa4b2c2);
  static Future<Uint8List> build(ExamDocumentKind kind,ExamDocumentData data)async{
    if(data.students.isEmpty||data.papers.isEmpty)throw StateError('No examination records to print.');
    return compute(_render,(kind:kind,data:data,assets:await SchoolPrintAssets.standard()),debugLabel:'exam-documents');
  }
  static pw.Widget _text(String value,{double size=9,bool bold=false,PdfColor color=navy})=>
    pw.Text(value,style:pw.TextStyle(fontSize:size,color:color,fontWeight:bold?pw.FontWeight.bold:pw.FontWeight.normal));
  static pw.Widget _header(pw.MemoryImage logo,String title,String subtitle)=>pw.Column(
    crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
      pw.Row(children:[pw.Image(logo,width:38,height:38),pw.SizedBox(width:10),
        pw.Expanded(child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
          _text(SchoolPrintIdentity.name,size:17,bold:true),
          _text(SchoolPrintIdentity.address+' | '+SchoolPrintIdentity.phones,size:8),
          _text(title,size:12,bold:true),
        ]))]),
      pw.Divider(color:navy),_text(subtitle,size:10,bold:true),pw.SizedBox(height:6),
    ]);
  static pw.Widget _signatures(List<String> labels)=>pw.Row(
    mainAxisAlignment:pw.MainAxisAlignment.spaceBetween,children:[
      for(final label in labels)pw.Column(children:[
        pw.SizedBox(width:122,child:pw.Divider(color:navy)),_text(label,size:8),
      ]),
    ]);
  static pw.Widget _table(List<String> headers,List<List<String>> rows,{Map<int,pw.TableColumnWidth>? widths,double size=8,double padding=4})=>
    pw.TableHelper.fromTextArray(headers:headers,data:rows,columnWidths:widths,
      headerStyle:pw.TextStyle(fontSize:size,fontWeight:pw.FontWeight.bold,color:PdfColors.white),
      headerDecoration:const pw.BoxDecoration(color:navy),cellStyle:pw.TextStyle(fontSize:size),
      cellPadding:pw.EdgeInsets.all(padding),oddRowDecoration:const pw.BoxDecoration(color:PdfColors.grey100),
      border:pw.TableBorder.all(color:line,width:.45));
  static Future<Uint8List> _render(_Job job)async{
    final a=job.assets,d=job.data,p=d.paper;
    final doc=pw.Document(theme:pw.ThemeData.withFont(base:pw.Font.ttf(a.regular),
      bold:pw.Font.ttf(a.bold),fontFallback:[pw.Font.ttf(a.arabic)]));
    final logo=pw.MemoryImage(a.icon.buffer.asUint8List(a.icon.offsetInBytes,a.icon.lengthInBytes));
    if(job.kind==ExamDocumentKind.slips){
      _slips(doc,logo,d);
    }else{
      final marks=job.kind==ExamDocumentKind.marks;
      final weight=examDocumentWeight(p,d.policy);
      final students=d.students;
      final status=p.status=='released'?'Released results':p.status=='submitted'?'Submitted — not released':'Draft — not released';
      final rows=<List<String>>[
        for(var i=0;i<students.length;i++)[
          (i+1).toString(),students[i].roll,students[i].name,
          if(marks)...[
            p.className,p.subject,
            d.blankMarks||!d.scores.containsKey(students[i].id)?'':examDocNumber(d.scores[students[i].id]!),
            examDocNumber(p.maximum),d.percent(students[i]),
            weight==null?'':weight.toString()+'%',
            d.grade(students[i]),d.remark(students[i]),
          ]else ...[students[i].guardian,'','','',''],
        ],
      ];
      doc.addPage(pw.MultiPage(pageFormat:marks?PdfPageFormat.a4.landscape:PdfPageFormat.a4,
        margin:const pw.EdgeInsets.all(26),maxPages:100,
        header:(_)=>pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
          _header(logo,marks?'EXAMINATION MARKS SHEET':'EXAMINATION ATTENDANCE SHEET',
            p.title+' | '+p.className+' | '+p.subject),
          _text('Paper: '+examDocText(p.data['paperType'])+'  |  Date: '+p.date+'  |  '+p.timing),
          if(marks)_text('Maximum: '+examDocNumber(p.maximum)+' | '+(d.blankMarks?'Blank marks register':status)
            +' | Grade policy: '+(d.policy?.name??'Not assigned'),size:8),
          if(!marks)_text('Room / Hall: __________________     Invigilator: __________________',size:9),
          _text('Registered candidates: '+students.length.toString(),size:8),pw.SizedBox(height:5),
        ]),footer:(c)=>pw.Align(alignment:pw.Alignment.centerRight,child:_text('Page '+c.pageNumber.toString()+' of '+c.pagesCount.toString(),size:8)),
        build:(_)=>[
          _table(marks?['#','Roll No.','Student name','Class','Subject','Obtained','Total','Paper %','Policy weight','Grade','Remarks']:
            ['#','Roll No.','Student name','Guardian','Present','Absent','Signature','Remarks'],rows,
            widths:marks?{
              0:const pw.FixedColumnWidth(23),1:const pw.FixedColumnWidth(46),2:const pw.FlexColumnWidth(2.2),
              3:const pw.FlexColumnWidth(),4:const pw.FlexColumnWidth(),5:const pw.FixedColumnWidth(48),
              6:const pw.FixedColumnWidth(36),7:const pw.FixedColumnWidth(47),8:const pw.FixedColumnWidth(52),
              9:const pw.FixedColumnWidth(32),10:const pw.FlexColumnWidth(1.3),
            }:{
              0:const pw.FixedColumnWidth(20),1:const pw.FixedColumnWidth(42),
              2:const pw.FlexColumnWidth(2),3:const pw.FlexColumnWidth(1.5),
              4:const pw.FixedColumnWidth(36),5:const pw.FixedColumnWidth(36),
              6:const pw.FlexColumnWidth(),7:const pw.FlexColumnWidth(),
            },padding:marks?4:6),
          pw.SizedBox(height:10),
          if(marks)_text('Recorded: '+(d.blankMarks?'—':d.scores.length.toString())+
            '   |   Unrecorded: '+(d.blankMarks?'—':(students.length-d.scores.length).toString()),size:9),
          if(!marks)_text('Present: ______   Absent: ______   Other: ______   Total: ______',size:10,bold:true),
          for(final warning in d.warnings)_text(warning,size:8),
          if(!marks)_text('Complete this register at the examination hall. No daily school attendance has been copied.',size:8),
          pw.SizedBox(height:22),
          _signatures(marks?['Subject teacher','Checked by','Examination controller']:['Invigilator','Checked by','Examination controller']),
        ]));
    }
    return doc.save();
  }
  static void _slips(pw.Document doc,pw.MemoryImage logo,ExamDocumentData d){
    if(d.papers.length>16)throw StateError('A roll slip supports up to 16 papers.');
    final page=PdfPageFormat.a4;
    const margin=22.0,gutter=12.0;
    final width=page.width-2*margin,height=(page.height-2*margin-gutter)/2;
    for(var i=0;i<d.students.length;i+=2){
      doc.addPage(pw.Page(pageFormat:page,margin:const pw.EdgeInsets.all(margin),build:(_)=>pw.Column(children:[
        _slip(logo,d,d.students[i],width,height),
        pw.SizedBox(height:gutter,child:pw.Center(child:pw.Text('----------------------  CUT HERE  ----------------------',
          style:const pw.TextStyle(fontSize:7,color:PdfColors.grey700)))),
        if(i+1<d.students.length)_slip(logo,d,d.students[i+1],width,height)
        else pw.SizedBox(width:width,height:height),
      ])));
    }
  }
  static pw.Widget _slip(pw.MemoryImage logo,ExamDocumentData d,ExamDocumentStudent s,double width,double height){
    final compact=d.papers.length>10;
    return pw.Container(width:width,height:height,padding:const pw.EdgeInsets.all(9),
      decoration:pw.BoxDecoration(border:pw.Border.all(color:navy,width:1.2)),
      child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.stretch,children:[
        pw.Row(children:[pw.Image(logo,width:33,height:33),pw.SizedBox(width:7),
          pw.Expanded(child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.center,children:[
            _text(SchoolPrintIdentity.name,size:14,bold:true),
            _text(SchoolPrintIdentity.address,size:8),
            _text('EXAMINATION ROLL NUMBER SLIP',size:10,bold:true),
          ])),
          pw.Container(padding:const pw.EdgeInsets.all(5),decoration:pw.BoxDecoration(border:pw.Border.all(color:navy)),
            child:pw.Column(children:[_text('ROLL NO.',size:7,bold:true),_text(s.roll,size:15,bold:true)])),
        ]),
        pw.Divider(color:navy),_text(d.paper.title,size:10,bold:true),
        _text('Student: '+s.name+'   |   Class: '+d.paper.className,size:9,bold:true),
        if(s.guardian.isNotEmpty)_text('Parent / Guardian: '+s.guardian,size:8),
        if(!d.paper.locked)_text('Current class roster — confirm exam eligibility.',size:7),
        pw.SizedBox(height:4),
        _table(['Date','Subject / paper','Time (PKT)'],[
          for(final p in d.papers)[p.date,p.subject+' / '+examDocText(p.data['paperType']),p.timing],
        ],widths:{0:const pw.FixedColumnWidth(72),1:const pw.FlexColumnWidth(2),2:const pw.FlexColumnWidth()},
          size:compact?6.6:8,padding:compact?1:2),
        pw.SizedBox(height:5),
        _text('Bring this slip to each examination. Arrive before the scheduled start; follow invigilator instructions.',size:7),
        pw.Spacer(),
        _signatures(['Examination controller','Principal']),
      ]));
  }
}
