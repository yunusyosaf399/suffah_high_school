import 'dart:typed_data';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'syllabus_repository.dart';
import 'examination_repository.dart';
import 'academic_timetable_repository.dart';

class AcademicPrintDocuments{
  static const navy=PdfColor.fromInt(0xff193354);
  static Future<(pw.Document,pw.MemoryImage)> _setup()async{
    final regular=await rootBundle.load('assets/fonts/NotoSans-Regular.ttf');
    final bold=await rootBundle.load('assets/fonts/NotoSans-Bold.ttf');
    final arabic=await rootBundle.load('assets/fonts/NotoSansArabic-Regular.ttf');
    final icon=await rootBundle.load('assets/icon/app_icon.png');
    final doc=pw.Document(theme:pw.ThemeData.withFont(base:pw.Font.ttf(regular),bold:pw.Font.ttf(bold),
      fontFallback:[pw.Font.ttf(arabic)]));
    final logo=pw.MemoryImage(icon.buffer.asUint8List(icon.offsetInBytes,icon.lengthInBytes));
    return (doc,logo);
  }
  static pw.Widget _header(pw.MemoryImage logo,String title,String subtitle)=>pw.Column(
    crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
      pw.Row(children:[pw.Image(logo,width:42,height:42),pw.SizedBox(width:10),
        pw.Expanded(child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
          pw.Text('Suffah High School',style:pw.TextStyle(color:navy,fontSize:18,fontWeight:pw.FontWeight.bold)),
          pw.Text(title,style:pw.TextStyle(fontSize:13,fontWeight:pw.FontWeight.bold)),
          pw.Text(subtitle,style:const pw.TextStyle(fontSize:9)),
        ]))]),
      pw.Divider(color:navy),pw.SizedBox(height:6),
    ]);
  static pw.Widget _footer(pw.Context c)=>pw.Align(alignment:pw.Alignment.centerRight,child:pw.Text(
    'Page '+c.pageNumber.toString()+' of '+c.pagesCount.toString(),style:const pw.TextStyle(fontSize:8)));

  /// Only published, authorized rows supplied by the timetable view are
  /// included. A teacher report stays chronological across their classes.
  static Future<Uint8List> timetable(List<SyllabusData> periods,SyllabusData year,{
    Map<String,String> teacherNames=const {},String scope='',bool groupByClass=true,TimetableSchedule schedule=TimetableSchedule.legacy,
  })async{
    if(periods.isEmpty)throw ArgumentError('No published timetable periods to print.');
    const weekdays=['Monday','Tuesday','Wednesday','Thursday','Friday','Saturday','Sunday'];
    final setup=await _setup(),doc=setup.$1,logo=setup.$2;
    final groups=<String,List<SyllabusData>>{};
    final sorted=[...periods]..sort((a,b){
      final day=(a['weekday'] as int).compareTo(b['weekday'] as int);
      if(day!=0)return day;
      final time=(a['startMinute'] as int).compareTo(b['startMinute'] as int);
      return time!=0?time:syllabusText(a['className']).compareTo(syllabusText(b['className']));
    });
    for(final row in sorted){
      final key=groupByClass?syllabusText(row['classId']):'scope';
      groups.putIfAbsent(key,()=>[]).add(row);
    }
    final keys=groups.keys.toList()..sort((a,b)=>syllabusText(groups[a]!.first['className']).compareTo(syllabusText(groups[b]!.first['className'])));
    for(final key in keys){
      final rows=groups[key]!;
      final name=groupByClass?syllabusText(rows.first['className']??rows.first['classId']):scope;
      doc.addPage(pw.MultiPage(pageFormat:PdfPageFormat.a4,margin:const pw.EdgeInsets.all(28),maxPages:100,
        header:(_)=>pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
          pw.Row(crossAxisAlignment:pw.CrossAxisAlignment.center,children:[
            pw.Image(logo,width:54,height:54),pw.SizedBox(width:12),
            pw.Expanded(child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
              pw.Text('The Suffah High School',style:pw.TextStyle(fontSize:19,fontWeight:pw.FontWeight.bold,color:navy)),
              pw.Text('Sakhra, Swat, Pakistan',style:const pw.TextStyle(fontSize:10)),
              pw.Text('0346 4071707  |  0347 9682935',style:const pw.TextStyle(fontSize:9)),
              pw.Text('thesuffahhighschool9@gmail.com',style:const pw.TextStyle(fontSize:9)),
            ])),
          ]),
          pw.Divider(color:navy),
          pw.Text(schedule.label,style:pw.TextStyle(fontSize:15,fontWeight:pw.FontWeight.bold,color:navy)),
          pw.Text([syllabusText(year['title']),if(name.isNotEmpty)name,if(groupByClass&&scope.isNotEmpty)scope,(schedule.status=='active'?'Published':'Archived')+' periods · Pakistan school time'].join(' | '),style:const pw.TextStyle(fontSize:9)),
          if(schedule.daily)pw.Text('Repeats: '+schedule.recurrence,style:const pw.TextStyle(fontSize:9)),
          if(schedule.daily&&schedule.days.contains(5)&&schedule.fridayEnd>0)pw.Text('Friday: periods ending after closing time are omitted.',style:const pw.TextStyle(fontSize:9)),
          pw.SizedBox(height:8),
        ]),footer:_footer,
        build:(_)=>[
          pw.TableHelper.fromTextArray(
            headers:[if(!schedule.daily)'Day','Time (PKT)',if(!groupByClass)'Class','Subject','Teacher',if(schedule.daily&&schedule.days.contains(5)&&schedule.fridayEnd>0)'Friday'],
            data:[for(final row in rows)[
              if(!schedule.daily)weekdays[(row['weekday'] as int)-1],
              timetableClock(row['startMinute'] as int)+' – '+timetableClock(row['endMinute'] as int),
              if(!groupByClass)syllabusText(row['className']??row['classId']),
              syllabusText(row['subject']),
              teacherNames[syllabusText(row['staffId'])]??syllabusText(row['staffId']),
              if(schedule.daily&&schedule.days.contains(5)&&schedule.fridayEnd>0)(row['endMinute'] as int)<=schedule.fridayEnd?'Yes':'—',
            ]],
            headerStyle:pw.TextStyle(color:PdfColors.white,fontWeight:pw.FontWeight.bold,fontSize:10),
            headerDecoration:const pw.BoxDecoration(color:navy),
            cellStyle:const pw.TextStyle(fontSize:9),
            cellPadding:const pw.EdgeInsets.symmetric(horizontal:6,vertical:5),
          ),
          pw.SizedBox(height:10),
          pw.Text(rows.length.toString()+(schedule.daily?' template periods per day.':' teaching periods per week.')+' Refer to school notices for changes.',style:const pw.TextStyle(fontSize:9)),
        ]));
    }
    return doc.save();
  }

  static Future<Uint8List> syllabus(SyllabusData plan,SyllabusData year)async{
    final setup=await _setup(),doc=setup.$1,logo=setup.$2;
    final topics=syllabusRows(plan['topics']);
    final subtitle=syllabusText(plan['className'])+' | '+syllabusText(year['title'])+' | '+(plan['published']==true?'Published':'Draft');
    doc.addPage(pw.MultiPage(pageFormat:PdfPageFormat.a4,margin:const pw.EdgeInsets.all(32),maxPages:200,
      header:(_)=>_header(logo,syllabusText(plan['subject'])+' syllabus',subtitle),footer:_footer,
      build:(_)=>[
        if(syllabusText(plan['book']).isNotEmpty)pw.Padding(padding:const pw.EdgeInsets.only(bottom:10),
          child:pw.Text('Textbook: '+syllabusText(plan['book']))),
        for(var i=0;i<topics.length;i++)pw.Container(padding:const pw.EdgeInsets.symmetric(vertical:7),
          decoration:const pw.BoxDecoration(border:pw.Border(bottom:pw.BorderSide(color:PdfColors.grey300))),
          child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
            pw.Text((i+1).toString()+'. '+syllabusText(topics[i]['chapter'])+' — '+syllabusText(topics[i]['topic']),
              style:pw.TextStyle(fontWeight:pw.FontWeight.bold,fontSize:11)),
            pw.Text([syllabusText(topics[i]['term']),if(syllabusText(topics[i]['due']).isNotEmpty)'Due '+syllabusText(topics[i]['due']),
              syllabusText(topics[i]['periods'])+' periods',if(syllabusText(topics[i]['pages']).isNotEmpty)'Pages '+syllabusText(topics[i]['pages'])].where((v)=>v.isNotEmpty).join(' | '),
              style:const pw.TextStyle(fontSize:9)),
            if(syllabusText(topics[i]['objective']).isNotEmpty)pw.Text(syllabusText(topics[i]['objective']),style:const pw.TextStyle(fontSize:9)),
          ])),
      ]));
    return doc.save();
  }
  static Future<Uint8List> dateSheet(List<SyllabusData> papers)async{
    if(papers.isEmpty)throw ArgumentError('No published papers to print.');
    final setup=await _setup(),doc=setup.$1,logo=setup.$2;
    final sorted=[...papers]..sort((a,b){
      final klass=syllabusText(a['className']??a['classId']).compareTo(syllabusText(b['className']??b['classId']));
      return klass!=0?klass:syllabusText(a['examDate']).compareTo(syllabusText(b['examDate']));
    });
    final title=syllabusText(sorted.first['sessionTitle']??sorted.first['title']);
    final groups=<String,List<SyllabusData>>{};
    for(final paper in sorted){groups.putIfAbsent(syllabusText(paper['className']??paper['classId']),()=>[]).add(paper);}
    for(final group in groups.entries){
      final range=scheduledExamDates(group.value.map((p)=>syllabusText(p['examDate'])));
      doc.addPage(pw.MultiPage(pageFormat:PdfPageFormat.a4,margin:const pw.EdgeInsets.all(32),maxPages:100,
        header:(_)=>_header(logo,title,group.key+' | '+(range==null?'Date sheet':range.$1+' – '+range.$2)),
        footer:_footer,build:(_)=>[
          pw.TableHelper.fromTextArray(
            headers:['Date','Subject / Paper','Time (PKT)','Marks'],
            data:[for(final p in group.value)[syllabusText(p['examDate']),syllabusText(p['subject'])+' / '+syllabusText(p['paperType']),
              examTiming(p),syllabusText(p['maxMarks'])]],
            headerStyle:pw.TextStyle(color:PdfColors.white,fontWeight:pw.FontWeight.bold,fontSize:10),
            headerDecoration:const pw.BoxDecoration(color:navy),
            cellStyle:const pw.TextStyle(fontSize:10),
            cellPadding:const pw.EdgeInsets.all(7),
          ),
          pw.SizedBox(height:12),pw.Text('Dates and times are based on the published timetable. Check the latest school notice for any rescheduling.',style:const pw.TextStyle(fontSize:9)),
        ]));
    }
    return doc.save();
  }
}
