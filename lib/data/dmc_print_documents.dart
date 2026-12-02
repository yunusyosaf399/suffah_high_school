import 'dart:typed_data';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'grade_policy.dart';
import 'school_print_identity.dart';

class DmcPrintDocuments{
  static const navy=PdfColor.fromInt(0xff193354);
  static pw.Widget _text(String value,{double size=10,bool bold=false,PdfColor? color})=>pw.Text(value,style:pw.TextStyle(fontSize:size,fontWeight:bold?pw.FontWeight.bold:pw.FontWeight.normal,color:color));
  static String _score(dynamic data){
    final s=GradeScore.parse(data);return s==null?'—':gradeNumber(s.obtained)+' / '+gradeNumber(s.maximum);
  }
  static String _number(dynamic v)=>v is num?gradeNumber(v):'—';
  static pw.Widget _header(pw.MemoryImage logo,String title,String serial)=>pw.Column(children:[
    pw.Row(children:[pw.Image(logo,width:55,height:55),pw.SizedBox(width:12),pw.Expanded(child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
      _text(SchoolPrintIdentity.name,size:19,bold:true,color:navy),
      _text(SchoolPrintIdentity.address+' · '+SchoolPrintIdentity.phones,size:8),
      _text(SchoolPrintIdentity.email,size:8),
      _text(title,size:14,bold:true),
    ]))]),
    pw.Divider(color:navy),pw.Align(alignment:pw.Alignment.centerRight,child:_text('Serial: '+serial,size:9,bold:true)),pw.SizedBox(height:8),
  ]);
  static pw.Widget _table(List<String> columns,List<List<String>> rows,{double size=8,double padding=4})=>pw.TableHelper.fromTextArray(headers:columns,data:rows,
    headerDecoration:const pw.BoxDecoration(color:navy),
    headerStyle:pw.TextStyle(fontSize:size,color:PdfColors.white,fontWeight:pw.FontWeight.bold),
    cellStyle:pw.TextStyle(fontSize:size),cellPadding:pw.EdgeInsets.all(padding),
    oddRowDecoration:const pw.BoxDecoration(color:PdfColors.grey100),border:pw.TableBorder.all(color:PdfColors.grey400,width:.4));
  static Future<Uint8List> build(List<Map<String,dynamic>> cards)async{
    if(cards.isEmpty||cards.length>100)throw ArgumentError('Choose 1–100 result cards.');
    final regular=await rootBundle.load('assets/fonts/NotoSans-Regular.ttf'),bold=await rootBundle.load('assets/fonts/NotoSans-Bold.ttf'),arabic=await rootBundle.load('assets/fonts/NotoSansArabic-Regular.ttf'),icon=await rootBundle.load('assets/icon/app_icon.png');
    final logo=pw.MemoryImage(icon.buffer.asUint8List(icon.offsetInBytes,icon.lengthInBytes));
    final doc=pw.Document(theme:pw.ThemeData.withFont(base:pw.Font.ttf(regular),bold:pw.Font.ttf(bold),fontFallback:[pw.Font.ttf(arabic)]));
    for(final c in cards){
      final rows=(c['subjects'] as List).map(gradeMap).toList(),policy=GradePolicy.fromData(gradeMap(c['policy'])),serial=gradeText(c['serial']);
      if(rows.isEmpty||rows.length>24)throw StateError('Invalid subject count for DMC '+serial);
      final active=policy.weights.entries.where((e)=>e.value>0).toList();
      final font=rows.length>18?7.2:8.7,padding=rows.length>18?2.2:3.5;
      doc.addPage(pw.Page(pageFormat:PdfPageFormat.a4,margin:const pw.EdgeInsets.all(28),build:(_)=>pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.stretch,children:[
        _header(logo,'Detailed Marks Certificate (DMC)',serial),
        _text(gradeText(c['title'])+' · Academic session '+gradeText(c['academicYear']),size:12,bold:true),
        pw.SizedBox(height:6),
        _text('Student: '+gradeText(c['studentName']),size:12,bold:true),
        _text('Father / guardian: '+gradeText(c['guardianName'])),
        _text('Admission: '+gradeText(c['studentId'])+'   |   Roll: '+gradeText(c['rollNo'])+'   |   Class: '+gradeText(c['className'])),
        pw.SizedBox(height:9),
        _table(['Subject','Actual obtained / max','Calculated / 100','Grade'],[for(final row in rows)[gradeText(row['subject']),_score(row['actual']),_number(row['calculated']),gradeText(row['grade'])]],size:font,padding:padding),
        pw.SizedBox(height:10),
        pw.Container(padding:const pw.EdgeInsets.all(9),decoration:pw.BoxDecoration(border:pw.Border.all(color:navy)),child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
          _text('Actual marks total: '+_number(c['actualTotal'])+' / '+_number(c['actualMaximum']),bold:true),
          _text('Calculated marks total: '+_number(c['calculatedTotal'])+' / '+_number(c['calculatedMaximum']),bold:true),
          _text('Final percentage: '+_number(c['percentage'])+'%     Overall grade: '+gradeText(c['grade']),size:12,bold:true,color:navy),
        ])),
        pw.SizedBox(height:8),
        _text('Issue date: '+gradeText(c['issueDate'])+' · Grading details on reverse.',size:8),
        pw.Spacer(),
        pw.Row(mainAxisAlignment:pw.MainAxisAlignment.spaceBetween,children:[_text('________________\nClass teacher'),_text('________________\nExamination controller'),_text('________________\nPrincipal')]),
        pw.SizedBox(height:8),_text('Front · 1 of 2',size:8),
      ])));
      const short={'term':'Term','first':'First','mid':'Mid','final':'Final','tests':'Tests','homework':'HW','assignment':'Assign.','attendance':'Attend.','activities':'Other'};
      doc.addPage(pw.Page(pageFormat:PdfPageFormat.a4,margin:const pw.EdgeInsets.all(28),build:(_)=>pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.stretch,children:[
        _header(logo,'Grading policy & serial record',serial),
        _text('Policy: '+policy.name,size:12,bold:true),
        _text('Policy reference: '+gradeText(c['policyId']),size:8),
        _text('Examination: '+gradeText(c['cycleId'])+' · Class: '+gradeText(c['className'])+' · Student: '+gradeText(c['studentId']),size:8),
        _text('Activity period: '+gradeText(c['periodStart'])+' to '+gradeText(c['periodEnd'])+' · Issued '+gradeText(c['issueDate']),size:8),
        pw.SizedBox(height:6),
        _table(['Component','Weight'],[for(final e in active)[gradeComponents[e.key]!,e.value.toString()+'%']],size:8,padding:2.5),
        pw.SizedBox(height:5),
        _text('Subject score = sum of (obtained ÷ maximum × component weight). Overall percentage = mean of calculated subject scores. Results are rounded to two decimals.',size:8),
        _text('Grade bands: '+[for(var i=0;i<gradeLabels.length;i++)gradeLabels[i]+' ≥ '+policy.thresholds[i].toString()+'%'].join('  ·  '),size:8,bold:true),
        pw.SizedBox(height:6),
        _text('Recorded component marks (obtained / maximum)',size:9,bold:true),
        _table(['Subject',for(final e in active)short[e.key]!, 'Weighted'],[for(final row in rows)[gradeText(row['subject']),for(final e in active)_score(gradeMap(row['components'])[e.key]),_number(row['calculated'])]],size:active.length>6?5.8:rows.length>18?6.5:7.5,padding:rows.length>18?1.6:2.5),
        pw.SizedBox(height:6),
        _text('Attendance: present and late ÷ saved present, late, absent and leave marks. Unmarked days excluded. Tests: released papers within the activity period. Homework, assignments and other activities use recorded graded tasks; verified legacy aggregate marks are used only where no graded task exists.',size:7),
        pw.Spacer(),_text('This serial identifies one student, class and examination. Reprints reproduce the original issued snapshot. Later examinations have separate serials.',size:8,bold:true),
        pw.SizedBox(height:4),_text('Reverse · 2 of 2',size:8),
      ])));
    }
    return doc.save();
  }
}
