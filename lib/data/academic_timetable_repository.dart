import 'package:cloud_firestore/cloud_firestore.dart';
import 'syllabus_repository.dart';

String timetableClock(int minute)=> (minute~/60).toString().padLeft(2,'0')+':'+(minute%60).toString().padLeft(2,'0');
bool timetableConflict(SyllabusData a,SyllabusData b){
  return a['weekday']==b['weekday']&&(a['classId']==b['classId']||a['staffId']==b['staffId'])&&
    (a['startMinute'] as int)<(b['endMinute'] as int)&&(b['startMinute'] as int)<(a['endMinute'] as int);
}
class AcademicTimetableRepository{
  AcademicTimetableRepository(this.repo);
  final SyllabusRepository repo;
  CollectionReference<SyllabusData> entries(String year)=>repo.years.doc(year).collection('timetable');
  Future<List<SyllabusRecord>> load(String year,{String? staffId,String? classId})async{
    Query<SyllabusData> q=entries(year);
    if(staffId!=null)q=q.where('staffId',isEqualTo:staffId);
    if(classId!=null)q=q.where('classId',isEqualTo:classId);
    final docs=(await repo.list(q)).cast<SyllabusRecord>().toList();
    docs.sort((a,b){final x=a.data()!,y=b.data()!;final d=(x['weekday'] as int).compareTo(y['weekday'] as int);return d==0?(x['startMinute'] as int).compareTo(y['startMinute'] as int):d;});
    return docs;
  }
  Future<void> save(String year,SyllabusData value,{SyllabusRecord? original})async{
    final day=value['weekday'],start=value['startMinute'],end=value['endMinute'];
    if(day is! int||day<1||day>7||start is! int||end is! int||start<0||end>1440||start>=end)throw ArgumentError('Invalid timetable period.');
    final lock=repo.years.doc(year).collection('timetable_control').doc('current');
    final rev=(await repo.get(lock)).data()?['revision'] as int? ?? 0;
    final existing=await load(year);
    if(existing.any((d)=>d.id!=original?.id&&timetableConflict(d.data()!,value)))throw StateError('Class or teacher already has an overlapping period.');
    final ref=original?.reference??entries(year).doc();
    await repo.db.runTransaction((tx)async{
      final v=await tx.get(lock),old=await tx.get(ref);
      if((v.data()?['revision'] as int? ?? 0)!=rev||old.data()?['updatedAt']!=original?.data()?['updatedAt'])throw StateError('Timetable changed. Refresh and try again.');
      tx.set(ref,{...value,'updatedAt':FieldValue.serverTimestamp()});
      tx.set(lock,{'revision':rev+1,'entryId':ref.id,'updatedAt':FieldValue.serverTimestamp()});
    }).timeout(const Duration(seconds:30));
  }

  Future<int> revision(String year)async{
    final lock=repo.years.doc(year).collection('timetable_control').doc('current');
    return (await repo.get(lock)).data()?['revision'] as int? ?? 0;
  }

  /// Firestore rules intentionally permit only one versioned entry per write.
  /// Publish reviewed additions in order, never delete existing periods.
  /// Abort on a changed revision; report already committed entries accurately.
  Future<int> addDraft(String year,List<SyllabusData> additions,{
    required int expectedRevision,void Function(int)? onSaved,
  })async{
    final lock=repo.years.doc(year).collection('timetable_control').doc('current');
    if(await revision(year)!=expectedRevision)throw StateError('Timetable changed. Refresh and generate a new preview.');
    final existing=(await load(year)).map((d)=>d.data()!).toList();
    if(await revision(year)!=expectedRevision)throw StateError('Timetable changed. Refresh and generate a new preview.');
    final checked=<SyllabusData>[];
    for(final value in additions){
      final day=value['weekday'],start=value['startMinute'],end=value['endMinute'];
      if(day is! int||day<1||day>7||start is! int||end is! int||start<0||end>1440||start>=end)throw ArgumentError('Invalid draft teaching period.');
      if(existing.any((r)=>timetableConflict(r,value))||checked.any((r)=>timetableConflict(r,value)))throw StateError('Draft contains overlapping periods. Refresh and generate again.');
      checked.add(value);
    }
    int saved=0;
    for(final value in checked){
      final ref=entries(year).doc();
      await repo.db.runTransaction((tx)async{
        final v=await tx.get(lock);
        final actual=v.data()?['revision'] as int? ?? 0;
        if(actual!=expectedRevision+saved)throw StateError('Timetable changed during publishing. Refresh before continuing.');
        tx.set(ref,{...value,'updatedAt':FieldValue.serverTimestamp()});
        tx.set(lock,{'revision':actual+1,'entryId':ref.id,'updatedAt':FieldValue.serverTimestamp()});
      });
      saved++;
      onSaved?.call(saved);
    }
    return saved;
  }

  Future<void> remove(String year,SyllabusRecord original)async{
    final lock=repo.years.doc(year).collection('timetable_control').doc('current');
    await repo.db.runTransaction((tx)async{
      final v=await tx.get(lock),old=await tx.get(original.reference);
      if(!old.exists||old.data()?['updatedAt']!=original.data()?['updatedAt'])throw StateError('Timetable changed. Refresh first.');
      tx.delete(original.reference);
      tx.set(lock,{'revision':(v.data()?['revision'] as int? ?? 0)+1,'entryId':original.id,'updatedAt':FieldValue.serverTimestamp()});
    });
  }
}
