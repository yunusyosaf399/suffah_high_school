import 'package:flutter_test/flutter_test.dart';
import '../lib/data/assistant_query.dart';
void main(){
 final snapshot=<String,dynamic>{'fromMonth':'2026-01','toMonth':'2026-06','downloadedAt':'2026-06-30','records':{'fees':[{'month':'2026-01','amountMinor':100,'paidMinor':60,'currency':'PKR'},{'month':'2026-02','amountMinor':200,'paidMinor':100,'currency':'PKR'}]}};
 test('month filters exact selection',(){
 final result=AssistantQuery.answer(snapshot,'fees 2026-01');
 expect(result,contains('Billed: 100'));expect(result,contains('Outstanding: 40'));
 });
 test('rejects outside cache',()=>expect(AssistantQuery.answer(snapshot,'fees 2026-07'),contains('outside')));
 test('rejects unsupported comparisons',()=>expect(AssistantQuery.answer(snapshot,'compare fees'),contains('not supported')));
 test('does not expose missing categories',()=>expect(AssistantQuery.answer(snapshot,'salary'),contains('Download')));
 test('relative month',()=>expect(AssistantQuery.answer(snapshot,'fees last month',now:DateTime(2026,3,1)),contains('Billed: 200')));
 test('recognizes basic Urdu fee month query',()=>expect(AssistantQuery.answer(snapshot,'فیس پچھلے مہینے',now:DateTime(2026,3,1)),contains('Billed: 200')));
 test('recognizes basic Roman Urdu fee month query',()=>expect(AssistantQuery.answer(snapshot,'fees pichle mahine',now:DateTime(2026,3,1)),contains('Billed: 200')));

 test('routes actual data questions but not app usage guidance',(){
 expect(AssistantQuery.wantsPrivate('Hello can you have access to my data'),isTrue);
 expect(AssistantQuery.wantsPrivate('How much fee is outstanding this month?'),isTrue);
 expect(AssistantQuery.wantsPrivate('How do I record attendance?'),isFalse);
 expect(AssistantQuery.wantsPrivate('Suggest classroom activities'),isFalse);
 expect(AssistantQuery.wantsPrivate('Show all staff records'),isTrue);
 });
 test('capability reply shows downloaded categories without records',(){
 final result=AssistantQuery.answer(snapshot,'Hello can you have access to my data');
 expect(result,contains('authorized downloaded data: fees'));
 expect(result,isNot(contains('Billed:')));
 });
 test('selection contains only the requested data category',(){
 Map<String,dynamic>? selected;
 AssistantQuery.answer({...snapshot,'records':{...(snapshot['records'] as Map),'students':[{'active':true}]}},'fees',onSelection:(data,category){selected=data;});
 expect((selected!['records'] as Map).keys,['fees']);
 });
 test('approved aggregate limits fee information to requested metric',(){
 final result=AssistantQuery.shareableSummary(snapshot,'fees','outstanding fees',AssistantQuery.answer(snapshot,'fees'));
 expect(result,contains('Outstanding:'));
 expect(result,isNot(contains('Paid:')));
 expect(result,isNot(contains('Billed:')));
 });
}
