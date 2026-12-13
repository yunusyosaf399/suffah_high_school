import {OWNER,safeId,fail} from './policy.js';
import {directoryMutationWrites} from './directory-feed.js';
export const enrollmentStatuses=['active','graduated','withdrawn','dismissed'];
export function enrollmentStatus(d){
  if(d.status==='draft')return 'draft';
  if(enrollmentStatuses.includes(d.enrollmentStatus))return d.enrollmentStatus;
  return d.active===false?'archived':'active';
}
export async function studentStatusMutation(db,tx,uid,account,body){
  const {id,status,expectedStatus,expectedChangeId,operationId}=body;
  if((uid!==OWNER&&account.role!=='principal'))fail(403,'Student status requires an owner or principal.');
  if(!safeId(id)||!safeId(operationId)||!enrollmentStatuses.includes(status)||!['archived',...enrollmentStatuses].includes(expectedStatus)||typeof expectedChangeId!=='string'||expectedChangeId.length>250)fail(400,'Invalid enrollment status request.');
  const reason=typeof body.reason==='string'?body.reason.trim():'';
  if(!reason||reason.length>1000)fail(400,'Enter a confidential reason (1–1000 characters).');
  const path='students/'+id,historyPath=path+'/status_history/'+operationId;
  const current=await db.get(path,tx);
  if(!current||current.data.status==='draft')fail(409,'Only admitted students can change enrollment status.');
  const d=current.data,previous=enrollmentStatus(d);
  const prior=await db.get(historyPath,tx);
  if(prior){
    if(prior.data.changedBy!==uid||prior.data.to!==status||prior.data.from!==expectedStatus||prior.data.reason!==reason||prior.data.previousChangeId!==expectedChangeId)fail(409,'Status operation already used.');
    return {writes:[],result:{id,status:previous}};
  }
  if(previous!==expectedStatus||(d.lastStatusChangeId??'')!==expectedChangeId)fail(409,'Student status changed. Reload and review.');
  if(previous===status)fail(400,'Choose a different status.');
  if(uid!==OWNER&&(status==='dismissed'||previous==='dismissed'||(previous!=='active'&&previous!=='archived')))fail(403,'Dismissal, reinstatement or correction of a closed enrollment requires the owner.');
  if(!safeId(d.classId))fail(409,'Student has no valid class placement.');
  const klass=await db.get('classes/'+d.classId,tx);
  if(!klass||(status==='active'&&klass.data.active!==true))fail(409,'An existing active class is required for reinstatement.');
  const isActive=status==='active';
  const effectiveDate=new Date(Date.now()+5*3600000).toISOString().slice(0,10);
  const patch={active:isActive,enrollmentStatus:status,lastStatusChangeId:operationId,enrollmentStatusDate:effectiveDate};
  const row={studentId:id,fullName:d.fullName??'',guardianName:d.guardianName??'',rollNo:d.rollNo??'',classId:d.classId,active:isActive};
  const writes=[db.write(path,patch,current.version,Object.keys(patch),['updatedAt']),
    db.write(historyPath,{studentId:id,from:previous,to:status,reason,effectiveDate,classId:d.classId,
      changedBy:uid,previousChangeId:expectedChangeId},undefined,undefined,['changedAt'])];
  for(const [p,data] of [['class_rosters/'+d.classId+'/students/'+id,row],['inventory_student_directory/'+id,row]]){
    const old=await db.get(p,tx);
    writes.push(db.write(p,data,old?.version,old?Object.keys(data):undefined,['updatedAt']));
  }
  // Keep parent links and historical records. Only eligibility is updated;
  // confidential disciplinary reasons are never copied to parent projections.
  const profilePath='parent_profiles/'+id,profile=await db.get(profilePath,tx);
  if(profile)writes.push(db.write(profilePath,{active:isActive},profile.version,['active']));
  writes.push(...await directoryMutationWrites(db,tx,path,d,{...d,...patch}));
  return {writes,result:{id,status}};
}
