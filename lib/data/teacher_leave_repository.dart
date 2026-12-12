import 'package:cloud_firestore/cloud_firestore.dart';
import 'syllabus_repository.dart';

/// One confidential request per teacher per Pakistan school day.
/// Approved staff IDs are indexed separately for owner-only cover planning.
class TeacherLeaveRepository {
  TeacherLeaveRepository(this.repo);
  final SyllabusRepository repo;
  DocumentReference<SyllabusData> day(String date)=>repo.db.collection('teacher_leave_days').doc(date);
  CollectionReference<SyllabusData> requests(String date)=>day(date).collection('requests');
  static String dateKey(DateTime date)=>syllabusDate(date);
  static DateTime schoolToday(){
    final now=DateTime.now().toUtc().add(const Duration(hours:5));
    return DateTime(now.year,now.month,now.day);
  }
  static Set<String> approvedIds(SyllabusData? data)=>
    (data?['approvedStaffIds'] as List? ?? []).whereType<String>().toSet();
  Future<Set<String>> approved(String date)async=>approvedIds((await repo.get(day(date))).data());
  Future<SyllabusRecord> own(String date,String staffId)=>repo.get(requests(date).doc(staffId));
  Future<List<SyllabusRecord>> all(String date)async=>(await repo.list(requests(date))).cast<SyllabusRecord>();
  Future<void> submit(String date,String staffId,String reason)async{
    final parsed=DateTime.tryParse(date),text=reason.trim();
    if(parsed==null||dateKey(parsed)!=date||date.compareTo(dateKey(schoolToday()))<0)throw ArgumentError('Choose today or a future school day.');
    if(text.length<5||text.length>1000)throw ArgumentError('Enter a reason of 5–1000 characters.');
    final uid=repo.uid,ref=requests(date).doc(staffId);
    await repo.db.runTransaction((tx)async{
      final old=await tx.get(ref);
      if(repo.uid!=uid||old.exists)throw StateError('A request already exists for this day. Refresh.');
      tx.set(ref,{'date':date,'staffId':staffId,'reason':text,'status':'pending',
        'requestedBy':uid,'requestedAt':FieldValue.serverTimestamp()});
    }).timeout(const Duration(seconds:30));
  }
  Future<void> decide(String date,String staffId,bool approve,String note)async{
    final text=note.trim();
    if(text.length>500)throw ArgumentError('Review note exceeds 500 characters.');
    final uid=repo.uid,ref=requests(date).doc(staffId),index=day(date);
    await repo.db.runTransaction((tx)async{
      final old=await tx.get(ref),summary=await tx.get(index);
      if(repo.uid!=uid||old.data()?['status']!='pending')throw StateError('Request changed. Refresh.');
      if(approve){
        final staff=await tx.get(repo.db.collection('staff').doc(staffId));
        if(staff.data()?['active']!=true||staff.data()?['roleType']!='teacher')throw StateError('Teacher is no longer active.');
        final ids=approvedIds(summary.data())..add(staffId);
        if(ids.length>200)throw StateError('Daily leave limit reached.');
        tx.set(index,{'date':date,'approvedStaffIds':ids.toList()..sort(),
          'revision':(summary.data()?['revision'] as int? ?? 0)+1,
          'updatedAt':FieldValue.serverTimestamp(),'updatedBy':uid,'lastStaffId':staffId});
      }
      tx.update(ref,{'status':approve?'approved':'rejected','reviewNote':text,
        'reviewedBy':uid,'reviewedAt':FieldValue.serverTimestamp()});
    }).timeout(const Duration(seconds:30));
  }
}
