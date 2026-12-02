import test from 'node:test';
import assert from 'node:assert/strict';
import {issueDmc,examPositions} from '../src/dmc.js';
import {OWNER} from '../src/policy.js';
function fixture(){
 const c='grade-4-a',cycle='2026_first',student='S1',policyId='p1',start='2026-08-01',end='2026-10-01';
 const policy={name:'Standard',weights:{term:60,first:0,mid:0,final:0,tests:0,homework:20,assignment:0,attendance:20,activities:0},thresholds:[90,80,70,60,50,0]};
 const map=new Map(Object.entries({['users/'+OWNER]:{role:'owner',active:true},'users/T1':{role:'teacher',active:true},'school_admin_control/mode':{mode:'production'},['exam_term_cycles/'+cycle]:{status:'closed',classIds:[c],paperIds:['E1'],academicYear:2026,title:'First Term',endDate:end},['grade_class_policies/'+c]:{policyId,policy},'grade_policies/p1':{policy},'examinations/E1':{classId:c,cycleId:cycle,subject:'Math',className:'Grade 4 A',resultStatus:'released',maxMarks:100,rosterSnapshot:{S1:{fullName:'Student',guardianName:'Father',rollNo:'1'}}},'examinations/E1/marks/S1':{score:80},'classwork/W1':{classId:c,kind:'homework',subject:'Math',active:true,dueDate:'2026-09-01'},'classwork/W1/grade_settings/current':{maximum:10},'classwork/W1/grade_scores/S1':{score:9,maximum:10},'attendance_days/D1':{classId:c,date:'2026-09-01'},'attendance_days/D2':{classId:c,date:'2026-09-02'},'attendance_days/D1/marks/S1':{status:'present'},'attendance_days/D2/marks/S1':{status:'absent'}}));
 const db={get:async p=>map.has(p)?{path:p,data:map.get(p)}:null,queryAll:async(root,key,value)=>[...map].filter(([p,d])=>p.split('/').length===2&&p.startsWith(root+'/')&&d[key]===value).map(([path,data])=>({path,data})),batchGet:async paths=>new Map(paths.filter(p=>map.has(p)).map(p=>[p,{path:p,data:map.get(p)}])),write:(path,data)=>({path,data}),transaction:async f=>{const out=await f('tx');for(const w of out.writes)map.set(w.path,w.data);return out.result;}};
 const term={obtained:80,maximum:100};
 const request={cycleId:cycle,classId:c,studentId:student,policyId,start,end,preview:{policyId,percentage:76,grade:'B',subjects:[{subjectId:'math',calculated:76,grade:'B',actual:term,components:{term,homework:{obtained:9,maximum:10},attendance:{obtained:1,maximum:2}}}]}};
 return {db,map,request};
}
test('DMC uses stored grades, attendance and released exam marks; reprint is immutable',async()=>{const {db,map,request}=fixture();const first=await issueDmc(db,OWNER,request);assert.equal(first.card.percentage,76);assert.equal(first.card.validation,'server-v1');map.set('examinations/E1/marks/S1',{score:99});const next=await issueDmc(db,OWNER,request);assert.deepEqual(next,first);});
test('rejects forged preview, missing graded activity and unauthorized issuer',async()=>{const {db,map,request}=fixture();await assert.rejects(issueDmc(db,OWNER,{...request,preview:{...request.preview,percentage:100}}));await assert.rejects(issueDmc(db,'T1',request));map.delete('classwork/W1/grade_scores/S1');await assert.rejects(issueDmc(db,OWNER,request),/Missing graded activity/);});

test('complete cohort ranks across classes with shared ties, no partial rank',async()=>{
 const {db,map,request}=fixture();
 const cycle=map.get('exam_term_cycles/'+request.cycleId);
 cycle.classIds.push('grade-5-a');cycle.paperIds.push('E2');
 const first=map.get('examinations/E1');
 first.rosterSnapshot.S2={fullName:'Second'};
 map.set('examinations/E1/marks/S2',{score:80});
 map.set('examinations/E2',{classId:'grade-5-a',cycleId:request.cycleId,subject:'Math',resultStatus:'released',maxMarks:50,rosterSnapshot:{S3:{fullName:'Third'}}});
 map.set('examinations/E2/marks/S3',{score:45});
 const p=await examPositions(db,request.cycleId,cycle,request.classId,request.studentId,'tx');
 assert.deepEqual(p,{classPosition:1,schoolPosition:2,classSize:2,schoolSize:3,rankPercentage:80,rankMethod:'released-exam-subject-mean-v1'});
 map.delete('examinations/E2/marks/S3');
 assert.equal(await examPositions(db,request.cycleId,cycle,request.classId,request.studentId,'tx'),null);
});
