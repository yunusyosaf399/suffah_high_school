import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../data/assistant_download.dart';
import '../data/assistant_report_export.dart';
import 'package:flutter/material.dart';

class AssistantReport extends StatelessWidget {
 const AssistantReport({super.key,required this.snapshot,required this.category,required this.summary});
 final Map<String,dynamic> snapshot;
 final String category,summary;
 @override Widget build(BuildContext context){
 final records=snapshot['records'];
 final value=records is Map?records[category]:null;
 final rows=value is List?value.whereType<Map>().toList():<Map>[];
 final groups=<String,Map<String,double>>{};
 int excluded=0;
 void add(String group,String label,double n){
 final g=groups.putIfAbsent(group,()=>{});g[label]=(g[label]??0)+n;
 }
 final counts=<String,int>{};
 for(final r in rows){
 final raw=r['month']??r['date']??r['examDate'];
 final month=raw is String&&RegExp(r'^\d{4}-(0[1-9]|1[0-2])').hasMatch(raw)?raw.substring(0,7):'Undated';
 if(category=='fees'||category=='salary'){
 final a=r['amountMinor'],p=r['paidMinor'],currency=r['currency'];
 if(a is! num||p is! num||!a.isFinite||!p.isFinite||a<0||p<0||currency is! String||currency.isEmpty){excluded++;continue;}
 final group='$currency • $month (minor units)';
 add(group,'Billed',a.toDouble());add(group,'Paid',p.toDouble());add(group,'Outstanding',a>p?(a-p).toDouble():0);
 }else if(category=='attendance'){
 add(month,(r['status']??'unknown').toString(),1);
 }else if(category=='exams'||category=='tests'){
 final score=r['score'],max=r['maxMarks'];
 if(score is! num||max is! num||!score.isFinite||!max.isFinite||max<=0||score<0||score>max){excluded++;continue;}
 add(month,'Mean paper percentage',100*score/max);counts[month]=(counts[month]??0)+1;
 }else if(category=='students'||category=='classes'){
 add('Cached records',(r['status']??'unspecified').toString(),1);
 }
 }
 if(category=='exams'||category=='tests'){
 for(final e in groups.entries){e.value['Mean paper percentage']=e.value['Mean paper percentage']!/counts[e.key]!;}
 }
 if(category=='analytics'&&value is Map){
 final list=value['rows'];
 if(list is List){for(final r in list.whereType<Map>()){
 final avg=r['average'];if(avg is num&&avg.isFinite&&avg>=0&&avg<=100)add((r['name']??'Unknown').toString(),'Average percentage',avg.toDouble());
 }}
 }
 final keys=groups.keys.toList()..sort();
 final theme=Theme.of(context);
 Future<void> export(bool pdf)async{
 final uid=FirebaseAuth.instance.currentUser?.uid;
 if(uid==null)return;
 final service=AssistantDownload(uid);
 try{
 final a=await service.account();
 if(await service.cacheScope(a)!=snapshot['scope'])throw StateError('Access changed.');
 if(!context.mounted)return;
 final yes=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('Export confidential report?'),content:const Text('The exported file is not encrypted. Anyone with access to the saved file can read it.'),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Export'))]));
 if(yes!=true||!context.mounted)return;
 final bytes=pdf?await AssistantReportExport.pdf(category,summary,groups):AssistantReportExport.xlsx(category,summary,groups);
 if(await service.cacheScope(await service.account())!=snapshot['scope']||!context.mounted)throw StateError('Access changed.');
 final ext=pdf?'pdf':'xlsx';
 final path=await FilePicker.platform.saveFile(dialogTitle:'Save school report',fileName:'suffah_ai_${category}_${DateTime.now().millisecondsSinceEpoch}.$ext',type:FileType.custom,allowedExtensions:[ext],bytes:bytes);
 if(path!=null&&Platform.isWindows){if(await service.cacheScope(await service.account())!=snapshot['scope'])throw StateError('Access changed.');await File(path).writeAsBytes(bytes,flush:true);}
 if(path!=null&&context.mounted)ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content:Text('Report exported.')));
 }catch(_){if(context.mounted)ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content:Text('Export failed. Check access and storage permissions.')));}
 }
 return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
 SelectableText(summary),
 Wrap(spacing:8,children:[OutlinedButton.icon(onPressed:()=>export(true),icon:const Icon(Icons.picture_as_pdf),label:const Text('Save PDF')),OutlinedButton.icon(onPressed:()=>export(false),icon:const Icon(Icons.table_chart),label:const Text('Save Excel'))]),
 if(keys.isNotEmpty)...[
 const Divider(),Text('Graphical breakdown',style:theme.textTheme.titleMedium),
 const Text('Percentage charts use a fixed 0–100 scale. Other bars scale within each group; compare exact values across groups.'),
 if(excluded>0)Text('$excluded incomplete or invalid records excluded from charts.'),
 for(final key in keys.take(120))...[
 Padding(padding:const EdgeInsets.only(top:12,bottom:4),child:Text(key,style:theme.textTheme.titleSmall)),
 for(final e in groups[key]!.entries)
 Builder(builder:(context){
 final max=category=='exams'||category=='tests'||category=='analytics'?100.0:groups[key]!.values.fold<double>(0,(a,b)=>a>b?a:b);
 final color=e.key=='Outstanding'||e.key=='absent'?theme.colorScheme.error:e.key=='Paid'||e.key=='present'?Colors.green:theme.colorScheme.primary;
 return Padding(padding:const EdgeInsets.symmetric(vertical:4),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
 Text('${e.key}: ${e.value.toStringAsFixed(e.value%1==0?0:1)}'),
 LinearProgressIndicator(value:max==0?0:(e.value/max).clamp(0.0,1.0).toDouble(),color:color,minHeight:9),
 ]));
 }),
 ],
 if(keys.length>120)const Text('Chart limited to first 120 groups; text summary includes the full selection.'),
 ]else const Text('No chartable values in this selection.'),
 ]);
 }
}
