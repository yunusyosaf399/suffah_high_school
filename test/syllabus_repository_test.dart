import 'package:flutter_test/flutter_test.dart';
import 'package:suffah_high_school/data/syllabus_repository.dart';
void main(){
  test('progress is weighted by planned periods',(){
    final topics=<SyllabusData>[{'id':'a','periods':2},{'id':'b','periods':8}];
    expect(syllabusCompletion(topics,{'a'}),.2);
    expect(syllabusCompletion(topics,{'a','b','unrelated'}),1);
    expect(syllabusCompletion([],{}),0);
  });
  test('academic dates sort consistently',(){
    expect(syllabusDate(DateTime(2027,2,3)),'2027-02-03');
  });
}
