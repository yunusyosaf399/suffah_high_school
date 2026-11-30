import 'package:flutter_test/flutter_test.dart';
import 'package:suffah_high_school/data/school_syllabus_ai.dart';

void main(){
 test('page batches preserve all text and page references',(){
   final text=List.filled(18000,'x').join();
   final batches=aiBookBatches([{'page':3,'text':text},{'page':4,'text':'last page'}]);
   expect(batches.length,2);
   expect(batches.expand((b)=>b).where((p)=>p['page']==3).map((p)=>p['text']).join(),text);
   expect(batches.last.last['page'],4);
 });
 test('exact duplicates are removed without replacing existing topics',(){
   expect(aiUniqueTopics([{'chapter':'Unit 1','topic':' Addition '},{'chapter':'Unit 1','topic':'Subtraction'}],[{'chapter':'unit 1','topic':'addition'}]).single['topic'],'Subtraction');
 });
 test('AI rows validate and never import arbitrary IDs or dates',(){
   final row={'chapter':'Unit 1','topic':'Addition','pages':'PDF 3','periods':3,'objective':'Add integers','term':'First Term','due':'','id':'untrusted'};
   final year={'terms':['First Term']};
   expect(validateAiTopics([row],year).single.containsKey('id'),false);
   expect(()=>validateAiTopics([{...row,'due':'2027-01-01'}],year),throwsFormatException);
   expect(()=>validateAiTopics([{...row,'periods':0}],year),throwsFormatException);
 });
 test('preserves page boundaries and Unicode characters',(){
   final pages=[{'page':1,'text':List.filled(10000,'x').join()},{'page':2,'text':List.filled(3000,'📚').join()}];
   final batches=aiBookBatches(pages);
   expect(batches.length,2);
   expect(batches[1].single['text'],pages[1]['text']);
 });
 test('long whitespace does not stall batching',(){
   final text='a'+List.filled(30000,' ').join()+'b';
   final batches=aiBookBatches([{'page':1,'text':text}]);
   expect(batches.expand((b)=>b).last['text'].toString().endsWith('b'),true);
 });

}
