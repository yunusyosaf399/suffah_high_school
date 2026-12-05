import 'package:flutter_test/flutter_test.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:suffah_high_school/data/school_downloads.dart';

void main(){
  test('downloaded student summaries exclude confidential profile fields',(){
    final row=projectSchoolDownloadRow('Students','ST-1',{
      'admissionNo':'ST-1','fullName':'Example student','classId':'C1','rollNo':'4',
      'active':true,'guardianPhone':'private','address':'private',
      'healthNotes':'private','documents':{'private':true},
    });
    expect(row,{'id':'ST-1','admissionNo':'ST-1','fullName':'Example student',
      'classId':'C1','rollNo':'4','active':true});
  });
  test('staff and finance summaries exclude account, payment and private fields',(){
    expect(projectSchoolDownloadRow('Staff','T1',{
      'fullName':'Example teacher','designation':'Teacher','email':'private',
      'phone':'private','salary':1000,'contract':'private',
    }),{'id':'T1','fullName':'Example teacher','designation':'Teacher'});
    for(final category in ['Fee bills','Fee bills · ST-1','Salary bills','My salary bills']){
      expect(projectSchoolDownloadRow(category,'bill',{
        'amountMinor':5000,'paidMinor':0,'month':'2026-12',
        'bankAccount':'private','updatedBy':'private','privateNotes':'private',
      }),{'id':'bill','amountMinor':5000,'paidMinor':0,'month':'2026-12'});
    }
  });
  test('only supported category fields and scalar data are stored',(){
    final time=Timestamp.fromDate(DateTime.utc(2026,12,5));
    final row=projectSchoolDownloadRow('My examinations','E1',{
      'title':'Test','examDate':time,'maxMarks':100,'rosterSnapshot':{'private':true},
      'subject':['invalid'],
    });
    expect(row.keys,unorderedEquals(['id','title','examDate','maxMarks']));
    expect(row['examDate'],time.toDate().toIso8601String());
    expect(schoolDownloadFields('Messages'),isEmpty);
  });
  test('expiry is bounded and rejects missing and future timestamps',(){
    final now=DateTime.utc(2026,12,5);
    expect(schoolDownloadFresh(now.millisecondsSinceEpoch,now),isTrue);
    expect(schoolDownloadFresh(now.subtract(const Duration(days:7)).millisecondsSinceEpoch,now),isTrue);
    expect(schoolDownloadFresh(now.subtract(const Duration(days:7,seconds:1)).millisecondsSinceEpoch,now),isFalse);
    expect(schoolDownloadFresh(now.add(const Duration(seconds:1)).millisecondsSinceEpoch,now),isFalse);
    expect(schoolDownloadFresh(null,now),isFalse);
  });
}
