import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:pdf/widgets.dart' as pw;

class AssistantReportExport {
 static String _xml(String s)=>s.replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'),'').replaceAll('&','&amp;').replaceAll('<','&lt;').replaceAll('>','&gt;').replaceAll('"','&quot;');
 static Future<Uint8List> pdf(String category,String summary,Map<String,Map<String,double>> groups)async{
 final doc=pw.Document();
 final logo=pw.MemoryImage((await rootBundle.load('assets/icon/app_icon.png')).buffer.asUint8List());
 doc.addPage(pw.MultiPage(maxPages:200,build:(_)=>[
 pw.Row(children:[pw.Image(logo,width:48,height:48),pw.SizedBox(width:12),pw.Expanded(child:pw.Text('Suffah High School',style:pw.TextStyle(fontSize:20,fontWeight:pw.FontWeight.bold)))]),
 pw.SizedBox(height:12),pw.Text('AI report: $category'),pw.Text('Generated UTC: ${DateTime.now().toUtc().toIso8601String()}'),
 pw.SizedBox(height:12),pw.Text(summary.replaceAll('•','-')),
 pw.SizedBox(height:12),
 pw.TableHelper.fromTextArray(headers:['Group','Metric','Value'],data:[for(final g in groups.entries)for(final e in g.value.entries)[g.key.replaceAll('•','-'),e.key,e.value.toStringAsFixed(2)]]),
 pw.Text('Confidential - exported from a local cached snapshot.'),
 ]));
 return doc.save();
 }
 static Uint8List xlsx(String category,String summary,Map<String,Map<String,double>> groups){
 final rows=<List<Object>>[
 ['Suffah High School'],['AI report',category],['Generated UTC',DateTime.now().toUtc().toIso8601String()],
 for(final line in summary.split('\n'))[line],
 ['Group','Metric','Value'],
 for(final g in groups.entries)for(final e in g.value.entries)[g.key,e.key,e.value],
 ];
 final sheet=StringBuffer('<?xml version="1.0" encoding="UTF-8"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>');
 for(var i=0;i<rows.length;i++){
 sheet.write('<row r="${i+1}">');
 for(var j=0;j<rows[i].length;j++){
 final v=rows[i][j],ref='${String.fromCharCode(65+j)}${i+1}';
 if(v is num){sheet.write('<c r="$ref"><v>$v</v></c>');}
 else{sheet.write('<c r="$ref" t="inlineStr"><is><t xml:space="preserve">${_xml(v.toString())}</t></is></c>');}
 }
 sheet.write('</row>');
 }
 sheet.write('</sheetData></worksheet>');
 final archive=Archive();
 void add(String path,String content){final bytes=utf8.encode(content);archive.addFile(ArchiveFile(path,bytes.length,bytes));}
 add('[Content_Types].xml','<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/></Types>');
 add('_rels/.rels','<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>');
 add('xl/workbook.xml','<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets><sheet name="AI Report" sheetId="1" r:id="rId1"/></sheets></workbook>');
 add('xl/_rels/workbook.xml.rels','<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/></Relationships>');
 add('xl/worksheets/sheet1.xml',sheet.toString());
 return Uint8List.fromList(ZipEncoder().encode(archive));
 }
}
