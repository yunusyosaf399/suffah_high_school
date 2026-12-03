/// Pure local calculations. Never sends records or results to a provider.
class AssistantLocalAnalysis {
 static String summarize(Map<String,dynamic> snapshot,String category){
 final records=snapshot['records'];
 if(records is! Map||!records.containsKey(category))return 'Download this category in AI Assistant & Data Cache first.';
 final value=records[category];
 final period='Cached period: ${snapshot['fromMonth']==''?'earliest':snapshot['fromMonth']} to ${snapshot['toMonth']==''?'latest':snapshot['toMonth']}. Downloaded: ${snapshot['downloadedAt']}.';
 if(category=='analytics'&&value is Map){
 return 'Teaching analytics\nReleased papers: ${value['released']}\nSubmitted papers: ${value['submitted']}\nAverage: ${value['average']??'Unavailable'}%\nSkipped papers: ${value['skipped']}\nTruncated: ${value['truncated']}\n$period';
 }
 if(value is! List)return 'Unsupported cached category.';
 final rows=value.whereType<Map>().toList();
 if(rows.isEmpty)return 'No records in this cached selection.\n$period';
 if(category=='fees'||category=='salary'){
 final totals=<String,List<num>>{};int skipped=0;
 for(final row in rows){
 final amount=row['amountMinor'],paid=row['paidMinor'],currency=row['currency'];
 if(amount is! num||paid is! num||!amount.isFinite||!paid.isFinite||amount<0||paid<0||currency is! String||currency.isEmpty){skipped++;continue;}
 final t=totals.putIfAbsent(currency,()=>[0,0,0]);t[0]+=amount;t[1]+=paid;t[2]+=amount>paid?amount-paid:0;
 }
 return [category=='fees'?'Fee summary':'Salary summary',for(final e in totals.entries)...[
 '${e.key} (minor currency units):','Billed: ${e.value[0]}','Paid: ${e.value[1]}','Outstanding: ${e.value[2]}'], 'Rows: ${rows.length}; incomplete rows excluded: $skipped.', 'Amounts are grouped by bill month, not payment transaction date. Totals include every cached bill category.',period].join('\n');
 }
 if(category=='attendance'){
 final counts=<String,int>{};
 for(final r in rows){final s=(r['status']??'unknown').toString().toLowerCase();counts[s]=(counts[s]??0)+1;}
 final present=counts['present']??0,absent=counts['absent']??0;
 return ['Attendance summary (authorized cached records)',for(final e in counts.entries)'${e.key}: ${e.value}', 'Present among present/absent records only: ${present+absent==0?'Unavailable':(100*present/(present+absent)).toStringAsFixed(1)+'%'}','Other statuses excluded from this percentage.',period].join('\n');
 }
 if(category=='exams'||category=='tests'){
 double sum=0;int count=0;
 for(final r in rows){final score=r['score'],max=r['maxMarks'];if(score is num&&max is num&&score.isFinite&&max.isFinite&&max>0&&score>=0&&score<=max){sum+=100*score/max;count++;}}
 return 'Cached assessment rows: ${rows.length}\nValid released mark rows: $count\nMean mark percentage: ${count==0?'Unavailable (metadata only or no released marks)':(sum/count).toStringAsFixed(1)+'%'}\n$period';
 }
 return 'Cached $category records: ${rows.length}. Includes all statuses in the downloaded selection.\n$period';
 }
}
