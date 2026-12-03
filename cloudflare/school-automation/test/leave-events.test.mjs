import test from 'node:test';
import assert from 'node:assert/strict';
import {eligibleStaff,eligibleParent,leaveContent,processLeaveEvent} from '../src/leave-events.js';
const owner='tQt6vca2zuagZipvknBwcmSRcrc2';
const event={requestId:'request',kind:'submitted',parentUid:'p',studentId:'s',fromDate:'2026-12-03',toDate:'2026-12-05',status:'pending',cursor:'',leaseUntil:'',notified:0,pushFailures:0};
test('staff and decision targets are restricted, with no private reasons in payload',()=>{
 for(const role of ['principal','teacher','examiner','accountant','clerk','canteen_seller','inventory_manager','it_admin']){
  assert.equal(eligibleStaff('staff',{role,active:true},'production'),true);
 }
 assert.equal(eligibleStaff(owner,{role:'owner',active:true},''),true);
 assert.equal(eligibleStaff('other',{role:'owner',active:true},''),false);
 assert.equal(eligibleStaff('p',{role:'parent',active:true},''),false);
 assert.equal(eligibleStaff('it',{role:'it_admin',active:true},''),false);
 assert.equal(eligibleStaff('teacher',{role:'teacher',active:true,removed:true},''),false);
 assert.equal(eligibleParent({role:'parent',active:true,linkedStudentIds:['s']},'s'),true);
 assert.equal(eligibleParent({role:'parent',active:true,linkedStudentIds:['x']},'s'),false);
 const content=leaveContent({...event,reason:'private medical reason',studentName:'Private name'});
 assert.equal(content.priority,'high');assert.match(content.detail,/2026-12-03/);assert.doesNotMatch(JSON.stringify(content),/private medical reason|Private name/);
 assert.equal(leaveContent({...event,kind:'decision',decision:'approved'}).title,'Leave request approved');
});
function mock(job,users){
 let saved={id:'event',path:'school_leave_events/event',data:job,updateTime:'v1'};
 const inbox=new Map(),pushes=[];
 const decode=f=>Object.fromEntries(Object.entries(f).map(([k,v])=>[k,v.stringValue??(v.integerValue!==undefined?Number(v.integerValue):v.booleanValue)]));
 const db={query:async(c,o)=>c==='school_leave_events'?(saved.data.status==='pending'?[saved]:[]):users.filter(x=>x.path>(o.after||'')).slice(0,o.pageSize),
  get:async p=>p==='school_admin_control/mode'?{data:{mode:'production'}}:p==='users/p'?{data:{role:'parent',active:true,linkedStudentIds:['s']}}:null,
  patch:async(p,f)=>{saved={...saved,data:decode(f),updateTime:'v2'};return saved;},
  createNotices:async(uid,items)=>{if(inbox.has(uid))return [];inbox.set(uid,items[0]);return items;},
  push:async(uid)=>{pushes.push(uid);return 0;}};
 return {db,inbox,pushes,get saved(){return saved;}};
}
test('leave submissions notify all eligible staff in bounded pages, decisions only parent',async()=>{
 const users=['accountant','clerk','examiner','inventory_manager','it_admin','parent','principal','teacher','canteen_seller'].map((role,i)=>({id:'u'+i,path:'users/u'+i,data:{role,active:true}}));
 const m=mock(event,users),budget={count:0};
 assert.equal(await processLeaveEvent(m.db,budget),true);
 assert.equal(m.saved.data.status,'pending');
 await processLeaveEvent(m.db,budget);
 assert.equal(m.saved.data.status,'done');
 assert.equal(m.inbox.size,8);assert.ok(!m.inbox.has('u5'));assert.equal(m.pushes.length,8);
 const decision=mock({...event,kind:'decision',decision:'rejected'},users);
 await processLeaveEvent(decision.db,budget);
 assert.deepEqual([...decision.inbox.keys()],['p']);assert.equal(decision.saved.data.status,'done');
});
