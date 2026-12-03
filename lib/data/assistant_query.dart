import 'assistant_local_analysis.dart';

class AssistantQuery {
 static String normalize(String question){
 return question.toLowerCase().trim()
 .replaceAll('is mahine','this month').replaceAll('pichle mahine','last month')
 .replaceAll('is saal','this year').replaceAll('pichle saal','last year')
 .replaceAll('اس مہینے','this month').replaceAll('پچھلے مہینے','last month')
 .replaceAll('اس سال','this year').replaceAll('پچھلے سال','last year')
 .replaceAll('فیس','fees').replaceAll('تنخواہ','salary').replaceAll('حاضری','attendance')
 .replaceAll('امتحان','exams').replaceAll('طلبہ','students').replaceAll('جماعتیں','classes')
 .replaceAll(RegExp(r'\b(hazri|haazri)\b'),'attendance')
 .replaceAll(RegExp(r'\b(tankhwa|tankhwah)\b'),'salary');
 }
 static List<String> categoriesFor(String question){
 final q=normalize(question);
 return <String>[
 if(RegExp(r'\b(fee|fees|tuition|dues)\b').hasMatch(q))'fees',
 if(RegExp(r'\b(salary|salaries|payroll)\b').hasMatch(q))'salary',
 if(RegExp(r'\b(attendance|absent|present)\b').hasMatch(q))'attendance',
 if(RegExp(r'\b(exam|exams|examination|examinations)\b').hasMatch(q))'exams',
 if(RegExp(r'\b(test|tests)\b').hasMatch(q))'tests',
 if(RegExp(r'\b(students|enrolment|enrollment)\b').hasMatch(q))'students',
 if(RegExp(r'\b(classes)\b').hasMatch(q))'classes',
 if(RegExp(r'\b(performance analytics|teaching analytics)\b').hasMatch(q))'analytics',
 ];
 }
 static bool accessQuestion(String question){final q=normalize(question);return RegExp(r'\b(access|see|read|have|view|available|downloaded|cached)\b').hasMatch(q)&&RegExp(r'\b(my data|school data|school records|cache|database|our data)\b').hasMatch(q)&&categoriesFor(question).isEmpty;}
 static bool wantsPrivate(String question){
 final q=normalize(question);
 if(accessQuestion(question))return true;
 if(categoriesFor(question).isEmpty)return false;
 if(RegExp(r'\b(how (do|can|to|should) (i|we|you)?\s*(add|create|generate|set|record|mark|improve|manage|collect|pay|configure|use|open|print|release|publish)|where (is|can|do)|tutorial|steps to|guide me|suggest|strategies|activities)\b').hasMatch(q))return false;
 return RegExp(r'\b(how much|how many|total|show|list|summary|report|my|our|actual|outstanding|paid|unpaid|this month|last month|this year|last year|today|yesterday|compare|average|count|balance|percentage|data|records)\b|\b20\d\d-\d\d\b').hasMatch(q)||RegExp(r'^(fees|salary|attendance|exams|tests|students|classes|teaching analytics)
 static String answer(Map<String,dynamic> snapshot,String question,{DateTime? now,void Function(Map<String,dynamic>,String)? onSelection}){
 final q=normalize(question);
 final matches=categoriesFor(question);
 if(accessQuestion(question)){final records=snapshot['records'];final available=records is Map?records.keys.join(', '):'';return available.isEmpty?'I can analyze records you download in Settings → AI Assistant & Data Cache. No categories are available in this cache.':'I can analyze your authorized downloaded data: '+available+'. Ask about one category and a period, for example fees this month. I do not read the live database or share your cache with the AI provider.';}
 if(matches.length!=1)return 'Ask about one data category at a time: fees, salary, attendance, exams, tests, students, classes or teaching analytics.';
 if(RegExp(r'\b(compare|highest|lowest|rank|individual|child|children|classwise|class|subject|today|yesterday|week|tuition|outstanding only)\b').hasMatch(q))return 'This specific breakdown is not supported yet. Ask for a category summary across the cached selection.';
 final category=matches.single;
 final date=now??DateTime.now().toUtc().add(const Duration(hours:5));
 String month(DateTime d)=>'${d.year}-${d.month.toString().padLeft(2,'0')}';
 final explicit=RegExp(r'\b\d{4}-(0[1-9]|1[0-2])\b').allMatches(q).map((m)=>m.group(0)!).toList();
 String? from,to;
 if(explicit.length>2)return 'Use at most two YYYY-MM dates.';
 if(explicit.isNotEmpty){from=explicit.first;to=explicit.last;}
 else if(q.contains('last month')){from=to=month(DateTime(date.year,date.month-1));}
 else if(q.contains('this month')){from=to=month(date);}
 else if(q.contains('this year')){from='${date.year}-01';to='${date.year}-12';}
 else if(q.contains('last year')){from='${date.year-1}-01';to='${date.year-1}-12';}
 else if(RegExp(r'\b(month|year|january|february|march|april|may|june|july|august|september|october|november|december|20\d\d)\b').hasMatch(q))return 'Use this month, last month, this year, last year or YYYY-MM.';
 if(from==null){final records=snapshot['records'];if(records is Map&&records.containsKey(category)){onSelection?.call({...snapshot,'records':{category:records[category]}},category);}return AssistantLocalAnalysis.summarize(snapshot,category);}
 if(category=='students'||category=='classes')return 'Historical counts are not supported for this category.';
 final cachedFrom=snapshot['fromMonth'],cachedTo=snapshot['toMonth'];
 if(cachedFrom is! String||cachedTo is! String||from.compareTo(to!)>0||(cachedFrom.isNotEmpty&&from.compareTo(cachedFrom)<0)||(cachedTo.isNotEmpty&&to.compareTo(cachedTo)>0))return 'Requested period is outside the cached range. Download that period first.';
 final records=snapshot['records'];
 if(records is! Map||records[category] is! List)return 'Download this category first.';
 final rows=<Map>[];
 for(final row in (records[category] as List).whereType<Map>()){
 final raw=row['date']??row['examDate']??row['month'];
 if(raw is! String||!RegExp(r'^\d{4}-(0[1-9]|1[0-2])').hasMatch(raw))return 'Some cached records have no usable date. A reliable period summary cannot be calculated.';
 final m=raw.substring(0,7);
 if(m.compareTo(from)>=0&&m.compareTo(to)<=0)rows.add(row);
 }
 final filtered=<String,dynamic>{...snapshot,'fromMonth':from,'toMonth':to,'records':{category:rows}};
 onSelection?.call(filtered,category);
 return AssistantLocalAnalysis.summarize(filtered,category);
 }
}
).hasMatch(q);
 }

 static String answer(Map<String,dynamic> snapshot,String question,{DateTime? now,void Function(Map<String,dynamic>,String)? onSelection}){
 final q=normalize(question);
 final matches=categoriesFor(question);
 if(matches.length!=1)return 'Choose one supported category: fees, salary, attendance, exams, tests, students or classes.';
 if(RegExp(r'\b(compare|highest|lowest|rank|individual|child|children|classwise|class|subject|today|yesterday|week|tuition|outstanding only)\b').hasMatch(q))return 'This specific breakdown is not supported yet. Ask for a category summary across the cached selection.';
 final category=matches.single;
 final date=now??DateTime.now().toUtc().add(const Duration(hours:5));
 String month(DateTime d)=>'${d.year}-${d.month.toString().padLeft(2,'0')}';
 final explicit=RegExp(r'\b\d{4}-(0[1-9]|1[0-2])\b').allMatches(q).map((m)=>m.group(0)!).toList();
 String? from,to;
 if(explicit.length>2)return 'Use at most two YYYY-MM dates.';
 if(explicit.isNotEmpty){from=explicit.first;to=explicit.last;}
 else if(q.contains('last month')){from=to=month(DateTime(date.year,date.month-1));}
 else if(q.contains('this month')){from=to=month(date);}
 else if(q.contains('this year')){from='${date.year}-01';to='${date.year}-12';}
 else if(q.contains('last year')){from='${date.year-1}-01';to='${date.year-1}-12';}
 else if(RegExp(r'\b(month|year|january|february|march|april|may|june|july|august|september|october|november|december|20\d\d)\b').hasMatch(q))return 'Use this month, last month, this year, last year or YYYY-MM.';
 if(from==null){onSelection?.call(snapshot,category);return AssistantLocalAnalysis.summarize(snapshot,category);}
 if(category=='students'||category=='classes')return 'Historical counts are not supported for this category.';
 final cachedFrom=snapshot['fromMonth'],cachedTo=snapshot['toMonth'];
 if(cachedFrom is! String||cachedTo is! String||from.compareTo(to!)>0||(cachedFrom.isNotEmpty&&from.compareTo(cachedFrom)<0)||(cachedTo.isNotEmpty&&to.compareTo(cachedTo)>0))return 'Requested period is outside the cached range. Download that period first.';
 final records=snapshot['records'];
 if(records is! Map||records[category] is! List)return 'Download this category first.';
 final rows=<Map>[];
 for(final row in (records[category] as List).whereType<Map>()){
 final raw=row['date']??row['examDate']??row['month'];
 if(raw is! String||!RegExp(r'^\d{4}-(0[1-9]|1[0-2])').hasMatch(raw))return 'Some cached records have no usable date. A reliable period summary cannot be calculated.';
 final m=raw.substring(0,7);
 if(m.compareTo(from)>=0&&m.compareTo(to)<=0)rows.add(row);
 }
 final filtered=<String,dynamic>{...snapshot,'fromMonth':from,'toMonth':to,'records':{category:rows}};
 onSelection?.call(filtered,category);
 return AssistantLocalAnalysis.summarize(filtered,category);
 }
}
