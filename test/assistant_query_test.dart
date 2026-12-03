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
}
