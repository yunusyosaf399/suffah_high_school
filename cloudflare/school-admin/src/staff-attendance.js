import {OWNER,fail,safeId} from './policy.js';
import {activeAccount,reviewAllowed,staffRoles,schoolDate} from './leave.js';

const statuses=['present','absent','late','leave','unmarked'];
const dateOK=d=>typeof d==='string'&&/^\d{4}-\d{2}-\d{2}$/.test(d)&&Number.isFinite(Date.parse(d+'T00:00:00Z'))&&new Date(d+'T00:00:00Z').toISOString().slice(0,10)===d;
const leaveDay=d=>'teacher_leave_days/'+d;
const leavePath=(d,s)=>leaveDay(d)+'/requests/'+s;
const attendancePath=d=>'staff_attendance_days/'+d;
const getAccount=async(db,uid,tx)=>(await db.get('users/'+uid,tx))?.data;
const text=(v,max)=>typeof v==='string'?v.trim().slice(0,max):'';
const ownStaff=(uid,u)=>activeAccount(uid,u)&&staffRoles.has(u.role)&&safeId(u.staffId);
async function linkedStaff(db,uid,u,tx){
  if(!ownStaff(uid,u))fail(403,'An active staff-linked school account is required.');
  const s=(await db.get('staff/'+u.staffId,tx))?.data;
  if(s?.active!==true||(u.role==='teacher'&&s.roleType!=='teacher'))fail(403,'Your linked staff profile is inactive.');
  return s;
}
async function eventId(date,staffId,kind){
  const hash=await crypto.subtle.digest('SHA-256',new TextEncoder().encode(JSON.stringify([date,staffId,kind])));
  return 'staff_'+Array.from(new Uint8Array(hash),x=>x.toString(16).padStart(2,'0')).join('');
}
async function eventWrite(db,date,staffId,requester,kind,decision=''){
  const id=await eventId(date,staffId,kind);
  return db.write('school_leave_events/'+id,{requestId:id,audience:'staff',staffId,requesterUid:requester,kind,
    fromDate:date,toDate:date,decision,status:'pending',cursor:'',leaseUntil:'',attempts:0,notified:0,pushFailures:0,createdAt:new Date().toISOString()});
}
function visible(row,name=''){
  return {id:row.path.split('/').pop(),staffId:row.data.staffId,date:row.data.date,reason:row.data.reason,status:row.data.status,
    reviewNote:row.data.reviewNote??'',staffName:name||row.data.staffName||row.data.staffId};
}
async function requireReviewer(db,uid,tx){
  const u=await getAccount(db,uid,tx);
  if(!reviewAllowed(uid,u))fail(403,'Only the owner or principal may manage staff attendance and review leave.');
  return u;
}
export async function staffAction(db,uid,b){
  const date=b.date;
  if(!dateOK(date)||date<'2000-01-01'||date>'2200-12-31')fail(400,'Choose a valid school date.');
  if(b.action==='staffLeaveList'){
    const u=await getAccount(db,uid);
    if(b.reviewer===true){
      await requireReviewer(db,uid);
      const page=await db.list(leaveDay(date)+'/requests',{size:201});
      if(page.cursor||page.rows.length>200)fail(409,'Too many leave requests for one day.');
      const staff=await db.batchGet(page.rows.map(r=>'staff/'+r.data.staffId));
      return {rows:page.rows.map(r=>visible(r,staff.get('staff/'+r.data.staffId)?.data?.fullName))};
    }
    await linkedStaff(db,uid,u);
    const row=await db.get(leavePath(date,u.staffId));
    return {rows:row?[visible(row)]:[]};
  }
  if(b.action==='staffLeaveSubmit'){
    const reason=typeof b.reason==='string'?b.reason.trim():'';
    if(date<schoolDate()||Date.parse(date)>Date.parse(schoolDate())+90*86400000||reason.length<5||reason.length>1000)fail(400,'Choose today or a date within 90 days and enter a reason of 5–1000 characters.');
    return db.transaction(async tx=>{
      const u=await getAccount(db,uid,tx),s=await linkedStaff(db,uid,u,tx),p=leavePath(date,u.staffId),old=await db.get(p,tx);
      if(old){
        if(old.data.requestedBy===uid&&old.data.reason===reason)return {writes:[],result:{request:visible(old),existing:true}};
        fail(409,'A leave request already exists for this day.');
      }
      const d={date,staffId:u.staffId,reason,status:'pending',requestedBy:uid,staffName:text(s.fullName,200),requestedAt:new Date().toISOString()};
      return {writes:[db.write(p,d,undefined,undefined,[],['requestedAt']),await eventWrite(db,date,u.staffId,uid,'submitted')],result:{request:visible({path:p,data:d})}};
    });
  }
  if(b.action==='staffLeaveReview'){
    if(!safeId(b.staffId)||!['approved','rejected'].includes(b.decision)||typeof b.note!=='string'||b.note.trim().length>500)fail(400,'Invalid leave decision.');
    return db.transaction(async tx=>{
      await requireReviewer(db,uid,tx);
      const p=leavePath(date,b.staffId),old=await db.get(p,tx),index=await db.get(leaveDay(date),tx);
      if(!old)fail(404,'Staff leave request not found.');
      if(old.data.requestedBy===uid)fail(403,'You cannot approve or reject your own request.');
      if(old.data.status!=='pending')fail(409,'Request already reviewed. Refresh.');
      if(!safeId(old.data.requestedBy))fail(409,'Requester account reference missing.');
      const reviewedAt=new Date().toISOString(),changes={status:b.decision,reviewNote:b.note.trim(),reviewedBy:uid,reviewedAt};
      const writes=[db.write(p,changes,old.version,Object.keys(changes),[],['reviewedAt']),await eventWrite(db,date,b.staffId,old.data.requestedBy,'decision',b.decision)];
      if(b.decision==='approved'){
        const s=(await db.get('staff/'+b.staffId,tx))?.data;
        if(s?.active!==true)fail(409,'Staff profile is no longer active.');
        const ids=[...new Set([...(index?.data.approvedStaffIds??[]),b.staffId])].sort();
        if(ids.length>200)fail(409,'Daily leave limit reached.');
        writes.push(db.write(leaveDay(date),{date,approvedStaffIds:ids,revision:(index?.data.revision??0)+1,updatedBy:uid,lastStaffId:b.staffId,updatedAt:reviewedAt},index?.version,undefined,[],['updatedAt']));
      }
      return {writes,result:{request:visible({path:p,data:{...old.data,...changes}})}};
    });
  }
  if(b.action==='staffAttendanceLoad'){
    await requireReviewer(db,uid);
    const [active,day,leave]=await Promise.all([db.queryAll('staff','active',true,undefined,1000),db.get(attendancePath(date)),db.get(leaveDay(date))]);
    const marks=day?.data.marks??{},roster=Object.fromEntries(active.map(r=>[r.path.split('/').pop(),{name:text(r.data.fullName,200),role:text(r.data.roleType,80),staffNo:text(r.data.staffNo,80),active:true}]));
    for(const [id,m] of Object.entries(marks))if(!roster[id])roster[id]={name:m.name??id,role:m.role??'',staffNo:m.staffNo??'',active:false};
    const approved=new Set(leave?.data.approvedStaffIds??[]);
    return {revision:day?.data.revision??0,rows:Object.entries(roster).map(([id,s])=>({id,...s,status:marks[id]?.status??'unmarked',approvedLeave:approved.has(id)}))};
  }
  if(b.action==='staffAttendanceSave'){
    if(date>schoolDate()||!Number.isInteger(b.revision)||b.revision<0||!Array.isArray(b.marks)||b.marks.length<1||b.marks.length>200||
      !b.marks.every(m=>m&&safeId(m.id)&&statuses.includes(m.status))||new Set(b.marks.map(m=>m.id)).size!==b.marks.length)fail(400,'Invalid attendance update (up to 200 staff per save; no future dates).');
    return db.transaction(async tx=>{
      await requireReviewer(db,uid,tx);
      const p=attendancePath(date),old=await db.get(p,tx);
      if((old?.data.revision??0)!==b.revision)fail(409,'Another administrator changed this register. Refresh before saving.');
      const staff=await db.batchGet(b.marks.map(m=>'staff/'+m.id),tx),marks={...(old?.data.marks??{})};
      const now=new Date().toISOString();
      for(const m of b.marks){
        const s=staff.get('staff/'+m.id)?.data;
        if(s?.active!==true)fail(409,'An edited staff profile is no longer active. Refresh.');
        if(m.status==='unmarked'){delete marks[m.id];continue;}
        marks[m.id]={status:m.status,name:text(s.fullName,200),role:text(s.roleType,80),staffNo:text(s.staffNo,80),updatedBy:uid,updatedAt:now};
      }
      if(Object.keys(marks).length>1000||JSON.stringify(marks).length>500000)fail(409,'Daily staff register exceeds its safe size.');
      const revision=b.revision+1;
      return {writes:[db.write(p,{date,marks,revision,updatedBy:uid,updatedAt:now},old?.version,undefined,[],['updatedAt'])],result:{revision,saved:b.marks.length}};
    });
  }
  fail(404,'Unknown staff action.');
}
