import {readFileSync} from 'node:fs';
import {test} from 'node:test';
import {initializeTestEnvironment,assertFails,assertSucceeds} from '@firebase/rules-unit-testing';
import {doc,setDoc,getDoc,serverTimestamp} from 'firebase/firestore';
const owner='tQt6vca2zuagZipvknBwcmSRcrc2';
test('valid Cloudflare monthly preferences are operator-only; audits remain server-only',async()=>{
 const env=await initializeTestEnvironment({projectId:'demo-suffah-inventory',firestore:{host:'127.0.0.1',port:8080,rules:readFileSync('../../firestore.rules','utf8')}});
 try{
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async c=>{
   await setDoc(doc(c.firestore(),'users/principal'),{role:'principal',active:true});
   await setDoc(doc(c.firestore(),'users/parent'),{role:'parent',active:true,linkedStudentIds:['s']});
  });
  const a=env.authenticatedContext(owner).firestore(),p=env.authenticatedContext('parent').firestore();
  const valid={category:'tuition',scheduleDay:31,scheduleMinute:480,scheduleTimeZone:'Asia/Riyadh',schedulerBackend:'cloudflare_v1',automaticEnabled:true,updatedBy:owner};
  const save=(db,data)=>setDoc(doc(db,'finance_generation_settings/tuition'),{...data,updatedAt:serverTimestamp()});
  await assertSucceeds(save(a,valid));
  for(const bad of [{scheduleDay:32},{scheduleDay:0},{scheduleMinute:1440},{scheduleMinute:-1},{scheduleTimeZone:'UTC+3'},{schedulerBackend:'bad'}])await assertFails(save(a,{...valid,...bad}));
  await assertFails(save(p,{...valid,updatedBy:'parent'}));
  await assertSucceeds(save(a,{category:'tuition',scheduleDay:27,automaticEnabled:false,updatedBy:owner}));
  await assertFails(save(a,{category:'tuition',scheduleDay:31,automaticEnabled:false,updatedBy:owner}));
  const plan={planId:'rent',name:'Rent',category:'Building',subcategory:'Rent',amountMinor:100000,active:true,currency:'PKR',updatedBy:owner,automaticEnabled:true,scheduleDay:31,scheduleMinute:0,scheduleTimeZone:'Asia/Karachi',schedulerBackend:'cloudflare_v1'};
  await assertSucceeds(setDoc(doc(a,'finance_recurring_plans/rent'),plan));
  await assertFails(setDoc(doc(p,'finance_recurring_plans/rent'),{...plan,updatedBy:'parent'}));
  await assertFails(setDoc(doc(a,'finance_scheduler_runtime/status'),{backend:'cloudflare_v1',lastHeartbeatAt:serverTimestamp()}));
  await assertFails(setDoc(doc(a,'finance_scheduler_runs/202612_tuition'),{status:'success'}));
  await assertFails(getDoc(doc(p,'finance_scheduler_runtime/status')));
 }finally{await env.cleanup();}
});
