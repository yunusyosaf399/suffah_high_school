// Server-only durable outbox. Every event is created in the same transaction
// as its leave request/decision. No requester can supply recipient IDs.
const S=stringValue=>({stringValue}),B=booleanValue=>({booleanValue}),I=n=>({integerValue:String(n)});
const F=(fieldPath,op,value)=>({fieldFilter:{field:{fieldPath},op,value}});
const staffRoles=new Set(['owner','principal','teacher','examiner','accountant','clerk','canteen_seller','inventory_manager','it_admin']);
const safeId=id=>typeof id==='string'&&/^[A-Za-z0-9_.-]{1,250}$/.test(id)&&id!=='.'&&id!=='..';
const owner='tQt6vca2zuagZipvknBwcmSRcrc2';
export const eligibleStaff=(uid,u,mode)=>u?.active===true&&u.removed!==true&&staffRoles.has(u.role)&&
  (u.role==='owner')===(uid===owner)&&(u.role!=='it_admin'||['development','production'].includes(mode));
export const eligibleParent=(u,studentId)=>u?.active===true&&u.removed!==true&&u.role==='parent'&&u.permissions?.parent_attendance!==false&&Array.isArray(u.linkedStudentIds)&&u.linkedStudentIds.includes(studentId);
export function leaveContent(event){
  const period=event.fromDate===event.toDate?event.fromDate:event.fromDate+' to '+event.toDate;
  return event.kind==='submitted'?
    {category:'leaveRequest',title:'New student leave request',detail:'Leave requested for '+period+'. Authorized school reviewers can open Leave requests.',priority:'high'}:
    {category:'leaveDecision',title:event.decision==='approved'?'Leave request approved':'Leave request rejected',detail:'Your linked child’s leave request for '+period+' was '+event.decision+'. View the decision in Leave requests.',priority:'high'};
}
async function noticeId(eventId,uid){
  const bytes=await crypto.subtle.digest('SHA-256',new TextEncoder().encode(JSON.stringify(['leave',eventId,uid])));
  return Array.from(new Uint8Array(bytes),b=>b.toString(16).padStart(2,'0')).join('');
}
const encode=v=>typeof v==='boolean'?B(v):typeof v==='number'?I(v):S(String(v??''));
const fields=d=>Object.fromEntries(Object.entries(d).map(([k,v])=>[k,encode(v)]));
export async function processLeaveEvent(db,budget,now=Date.now()){
  const jobs=await db.query('school_leave_events',{filters:[F('status','EQUAL',S('pending'))],one:true});
  if(!jobs.length)return false;
  const job=jobs[0],d=job.data;
  if(Date.parse(d.leaseUntil)>now)return false;
  const valid=safeId(job.id)&&safeId(d.requestId)&&safeId(d.parentUid)&&safeId(d.studentId)&&
    ['submitted','decision'].includes(d.kind)&&/^\d{4}-\d{2}-\d{2}$/.test(d.fromDate)&&/^\d{4}-\d{2}-\d{2}$/.test(d.toDate)&&
    (d.kind==='submitted'||['approved','rejected'].includes(d.decision));
  let state={...d,leaseUntil:new Date(now+120000).toISOString()};
  if(!valid){await db.patch(job.path,fields({...state,status:'failed',leaseUntil:'',error:'Invalid event'}),job);return true;}
  let locked;
  try{locked=await db.patch(job.path,fields(state),job);}catch(e){if(/status (400|409|412)$/.test(e.message))return true;throw e;}
  const send=async(uid)=>{
    const notice={id:await noticeId(job.id,uid),...leaveContent(d)};
    const created=await db.createNotices(uid,[notice]);
    if(created.length){
      state.notified=Number(state.notified||0)+1;
      try{state.pushFailures=Number(state.pushFailures||0)+await db.push(uid,created);}
      catch(_){state.pushFailures=Number(state.pushFailures||0)+1;}
    }
  };
  try{
    if(d.kind==='decision'){
      const u=(await db.get('users/'+d.parentUid))?.data;
      if(eligibleParent(u,d.studentId))await send(d.parentUid);
      state.status='done';
    }else{
      const mode=(await db.get('school_admin_control/mode'))?.data?.mode;
      const users=await db.query('users',{filters:[F('active','EQUAL',B(true))],fields:['role','active','removed'],after:state.cursor||'',pageSize:8});
      let processed=0;
      for(const row of users){
        // Leave capacity for persistence and the next recipient's reads.
        if(budget.count>28)break;
        if(eligibleStaff(row.id,row.data,mode))await send(row.id);
        state.cursor=row.path;processed++;
      }
      if(users.length<8&&processed===users.length)state.status='done';
    }
    state.attempts=0;state.error='';
  }catch(e){
    state.attempts=Number(state.attempts||0)+1;
    state.error='Leave notification batch failed';
    if(state.attempts>=5)state.status='failed';
  }finally{
    state.leaseUntil='';
    state.updatedAt=new Date(now).toISOString();
    await db.patch(job.path,fields(state),locked);
  }
  return true;
}
