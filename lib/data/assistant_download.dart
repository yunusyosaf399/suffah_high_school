import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'school_user_service.dart';
import 'parent_portal_repository.dart';
import 'teacher_portal_repository.dart';
import 'assistant_cache.dart';

class AssistantDownload {
 AssistantDownload(this.uid);
 final String uid;
 final db=FirebaseFirestore.instance;
 static const server=GetOptions(source:Source.server);
 static const categories=<String,List<String>>{
 'owner':['students','classes','fees','salary','attendance','exams','tests'],
 'parent':['attendance','fees','exams','tests'],
 'teacher':['salary','analytics'],
 };
 Future<Map<String,dynamic>> chatAccount()async{
 if(FirebaseAuth.instance.currentUser?.uid!=uid)throw StateError('Account changed.');
 final a=(await db.collection('users').doc(uid).get(server)).data();
 if(a==null||a['active']!=true||a['removed']==true||(a['role']=='owner'?accountPermissions(a['permissions'])['ai_assistant']==false:accountPermissions(a['permissions'])['ai_assistant']!=true)||!const ['owner','principal','teacher','parent','examiner','canteen_seller','inventory_manager'].contains(a['role'])||(a['role']=='owner'&&uid!=schoolOwnerUid))throw StateError('AI download access unavailable.');
 if(FirebaseAuth.instance.currentUser?.uid!=uid)throw StateError('Account changed.');
 return a;
 }
 Future<Map<String,dynamic>> account()async{
 final a=await chatAccount();
 if(!categories.containsKey(a['role']))throw StateError('Local data is not available for this role.');
 return a;
 }
 String fingerprint(Map<String,dynamic> a){
 final p=accountPermissions(a['permissions']);final keys=p.keys.toList()..sort();
 final children=(a['linkedStudentIds'] as List? ?? []).whereType<String>().toList()..sort();
 return [uid,a['role'],a['staffId'],children,for(final k in keys)'$k:${p[k]}'].join('|');
 }
 Future<String> cacheScope(Map<String,dynamic> a)async{
 final base=fingerprint(a);
 if(a['role']!='teacher')return base;
 final staffId=a['staffId'];
 if(staffId is! String||staffId.isEmpty)throw StateError('Teacher profile not linked.');
 final assignments=await db.collection('teacher_assignments').where('staffId',isEqualTo:staffId).limit(1001).get(server);
 if(assignments.docs.length>1000)throw StateError('Too many assignments to verify safely.');
 final keys=assignments.docs.map((d){final data=d.data();return [d.id,data['active'],data['classId'],data['subjectId'],data['subject']].join(':');}).toList()..sort();
 final staff=(await db.collection('staff').doc(staffId).get(server)).data();
 if(staff==null||staff['active']!=true||staff['roleType']!='teacher')throw StateError('Teacher profile inactive.');
 if(fingerprint(await account())!=base)throw StateError('Access changed.');
 return [base,...keys].join('|');
 }
 static Map<String,dynamic> pick(Map<String,dynamic> d,List<String> fields)=>{for(final k in fields)if(d[k] is String||d[k] is num||d[k] is bool)k:d[k]};
 static bool inPeriod(Map<String,dynamic> row,String from,String to){
 if(from.isEmpty&&to.isEmpty)return true;
 final date=(row['date']??row['examDate']??row['month']??'').toString();
 if(date.length<7)return false;
 final month=date.substring(0,7);
 return (from.isEmpty||month.compareTo(from)>=0)&&(to.isEmpty||month.compareTo(to)<=0);
 }
 Future<Map<String,dynamic>> readValidated(String passphrase)async{
 final before=await account();
 final cache=AssistantCache(uid);
 final snapshot=await cache.read(passphrase);
 if(snapshot.isEmpty)return snapshot;
 final after=await account();
 if(snapshot['scope']!=await cacheScope(after)||fingerprint(before)!=fingerprint(after)){
 await cache.clear();throw StateError('Cached permissions changed. Download again.');
 }
 return snapshot;
 }
 Future<void> sync(String passphrase,void Function(int,int) progress)async{
 final snapshot=await readValidated(passphrase);
 if(snapshot.isEmpty)throw StateError('Download data first.');
 final records=snapshot['records'] as Map;
 await download(records.keys.cast<String>().toSet(),snapshot['fromMonth'] as String,snapshot['toMonth'] as String,passphrase,progress);
 }
 Future<void> download(Set<String> selected,String from,String to,String passphrase,void Function(int,int) progress)async{
 final a=await account(),role=a['role'] as String;
 if(selected.isEmpty||!categories[role]!.toSet().containsAll(selected))throw StateError('Invalid data selection.');
 final scope=await cacheScope(a);
 final output=<String,dynamic>{};int done=0;
 for(final category in selected){
 if(fingerprint(await account())!=fingerprint(a))throw StateError('Access changed. Retry download.');
 if(role=='parent'){
 final rows=<Map<String,dynamic>>[];
 final repo=ParentPortalRepository();
 for(final id in (a['linkedStudentIds'] as List? ?? []).whereType<String>().toSet()){
 final result=await repo.section(id,category);
 for(final row in (result['rows'] as List? ?? []).whereType<Map>()){
 final clean=pick(Map<String,dynamic>.from(row),['date','month','examDate','status','title','category','subject','score','maxMarks','amountMinor','paidMinor','currency','resultStatus']);
 if(inPeriod(clean,from,to))rows.add({'childId':id,...clean});
 }
 }
 output[category]=rows;
 }else if(role=='teacher'){
 if(category=='analytics'&&(from.isNotEmpty||to.isNotEmpty))throw StateError('Teaching analytics currently requires All time.');
 final result=await TeacherPortalRepository().load(category);
 output[category]=category=='salary'?(result['rows'] as List? ?? []).whereType<Map>().map((r)=>pick(Map<String,dynamic>.from(r),['month','title','amountMinor','paidMinor','currency','status'])).where((r)=>inPeriod(r,from,to)).toList():result;
 }else if(category=='attendance'||category=='exams'||category=='tests'){
 final rows=<Map<String,dynamic>>[];
 final attendance=category=='attendance';
 final collection=db.collection(attendance?'attendance_days':'examinations');
 final field=attendance?'date':'examDate';
 Query<Map<String,dynamic>> query=collection;
 if(from.isNotEmpty)query=query.where(field,isGreaterThanOrEqualTo:from);
 if(to.isNotEmpty)query=query.where(field,isLessThanOrEqualTo:to+'-31');
 query=query.orderBy(field).orderBy(FieldPath.documentId);
 QueryDocumentSnapshot<Map<String,dynamic>>? last;
 int scanned=0;
 while(true){
 final page=await (last==null?query:query.startAfterDocument(last)).limit(100).get(server);
 for(final doc in page.docs){
 if(++scanned>10000)throw StateError('Too many attendance days or papers. Select a shorter period.');
 final data=doc.data();
 if(!attendance&&((data['kind']=='test')!=(category=='tests')))continue;
 if(!inPeriod(data,from,to))continue;
 final base=pick(data,attendance?['date','classId']:['examDate','subject','classId','className','title','maxMarks','resultStatus','kind']);
 if(!attendance&&data['resultStatus']!='released'){rows.add({...base,'paperId':doc.id});continue;}
 QueryDocumentSnapshot<Map<String,dynamic>>? markLast;
 final marks=doc.reference.collection('marks').orderBy(FieldPath.documentId);
 final previousCount=rows.length;
 while(true){
 final batch=await (markLast==null?marks:marks.startAfterDocument(markLast)).limit(200).get(server);
 for(final mark in batch.docs){
 final values=mark.data();
 if(attendance&&values['status']=='unmarked')continue;
 rows.add({...base,...pick(values,attendance?['status']:['score']),if(!attendance)'paperId':doc.id});
 if(rows.length>50000)throw StateError('More than 50,000 records. Download a shorter period.');
 }
 if(batch.docs.length<200)break;
 markLast=batch.docs.last;
 if(fingerprint(await account())!=fingerprint(a))throw StateError('Access changed.');
 }
 if(!attendance&&rows.length==previousCount)rows.add({...base,'paperId':doc.id});
 }
 if(rows.length>50000)throw StateError('Too many records. Choose a shorter period.');
 if(page.docs.length<100)break;
 last=page.docs.last;
 if(fingerprint(await account())!=fingerprint(a))throw StateError('Access changed.');
 }
 output[category]=rows;
 }else{
 final collection=const {'fees':'finance_fee_bills','salary':'finance_salary_bills','exams':'examinations'}[category]??category;
 final fields=category=='students'?['classId','status','active']:category=='classes'?['name','section','active']:category=='exams'?['examDate','subject','title','classId','maxMarks','resultStatus']:['month','category','amountMinor','paidMinor','currency','status','classId'];
 final rows=<Map<String,dynamic>>[];
 QueryDocumentSnapshot<Map<String,dynamic>>? last;
 while(true){
 final q=db.collection(collection).orderBy(FieldPath.documentId);
 final page=await (last==null?q:q.startAfterDocument(last)).limit(200).get(server);
 for(final doc in page.docs){final row=pick(doc.data(),fields);if(['students','classes'].contains(category)||inPeriod(row,from,to))rows.add(row);}
 if(rows.length>50000)throw StateError('Too many records. Choose fewer categories.');
 if(page.docs.length<200)break;
 last=page.docs.last;
 if(fingerprint(await account())!=fingerprint(a))throw StateError('Access changed.');
 }
 output[category]=rows;
 }
 progress(++done,selected.length);
 }
 if(await cacheScope(await account())!=scope)throw StateError('Access changed.');
 await AssistantCache(uid).save({'scope':scope,'downloadedAt':DateTime.now().toUtc().toIso8601String(),'fromMonth':from,'toMonth':to,'records':output},passphrase);
 }
}
