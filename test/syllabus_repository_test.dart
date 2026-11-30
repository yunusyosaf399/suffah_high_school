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
  test('assessment suggests only topics due by the paper date',(){
    final topics=<SyllabusData>[
      {'id':'a','chapter':'Numbers','topic':'Place value','due':'2026-11-01'},
      {'id':'b','chapter':'Fractions','topic':'Compare fractions','due':'2026-11-30'},
      {'id':'c','chapter':'Geometry','topic':'Angles','due':'2026-12-01'},
      {'id':'d','chapter':'Revision','topic':'Review','due':''},
    ];
    final ids=syllabusDueTopicIds(topics,'2026-11-30');
    expect(ids,{'a','b'});
    final snapshot=syllabusCoverageText('2026–2027',topics,ids);
    expect(snapshot,'2026–2027\nNumbers — Place value\nFractions — Compare fractions');
    topics[0]['topic']='Updated title';
    expect(snapshot,contains('Place value'));
    expect(syllabusCoverageText('2026–2027',topics,{}),'');
  });
  test('copy resets schedule without mutating the original topic',(){
    final old=<SyllabusData>[{'id':'x','chapter':'Unit 1','topic':'Algebra','due':'2026-10-01','term':'First Term','periods':12}];
    final copied=syllabusCopyTopics(old);
    expect(copied.single['due'],'');
    expect(copied.single['term'],'');
    expect(copied.single['periods'],12);
    expect(old.single['due'],'2026-10-01');
  });
  test('enrollment year matching handles common label formatting',(){
    expect(syllabusYearKey(' 2026 – 2027 '),syllabusYearKey('2026-2027'));
    expect(syllabusYearKey(null),'');
  });

}
