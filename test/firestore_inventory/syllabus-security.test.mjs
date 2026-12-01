import { readFileSync } from 'node:fs';
import { test, before, beforeEach, after } from 'node:test';
import { initializeTestEnvironment, assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import { doc, setDoc, updateDoc, getDoc, getDocs, collection, query, where, serverTimestamp, Timestamp, writeBatch } from 'firebase/firestore';
const ownerId='tQt6vca2zuagZipvknBwcmSRcrc2', teacherId='teacher-test', parentId='parent-test', otherId='other-teacher';
let env;
const db=uid=>env.authenticatedContext(uid).firestore();
const yearId='year-test', c='grade-4-a', s='math';
const planPath='syllabus_classes/'+c+'/years/'+yearId+'/plans/'+s;
const year={title:'2026–2027',start:'2026-04-01',end:'2027-03-31',terms:['First Term','Mid Term','Final Term'],status:'active'};
const topic={id:'topic-a',chapter:'Numbers',topic:'Addition',periods:10,due:'2026-05-01',term:'First Term',pages:'1–5',objective:'Add numbers'};
before(async()=>{env=await initializeTestEnvironment({projectId:'demo-suffah-academic',firestore:{host:'127.0.0.1',port:8080,rules:readFileSync('../../firestore.rules','utf8')}});});
after(async()=>{if(env)await env.cleanup();});
beforeEach(async()=>{
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async context=>{
    const d=context.firestore();
    for(const [uid,staffId] of [[teacherId,'staff-a'],[otherId,'staff-b']]){
      await setDoc(doc(d,'users',uid),{role:'teacher',staffId,active:true,permissions:{teacher_syllabus:true}});
      await setDoc(doc(d,'staff',staffId),{roleType:'teacher',active:true});
    }
    await setDoc(doc(d,'users',parentId),{role:'parent',active:true,linkedStudentIds:['child-a'],permissions:{parent_syllabus:true}});
    await setDoc(doc(d,'students','child-a'),{classId:c,status:'admitted',active:true});
    await setDoc(doc(d,'classes',c),{active:true});
    await setDoc(doc(d,'classes',c,'subjects',s),{active:true,name:'Mathematics'});
    await setDoc(doc(d,'teacher_assignments','staff-a__'+c+'__'+s),{staffId:'staff-a',classId:c,subjectId:s,subject:'Mathematics',active:true});
    await setDoc(doc(d,'academic_years',yearId),{...year,updatedAt:Timestamp.now()});
    await setDoc(doc(d,planPath),{classId:c,yearId,subjectId:s,subject:'Mathematics',className:'Grade 4 A',book:'Math',topics:[topic],published:true,updatedAt:Timestamp.now()});
  });
});
test('academic-year updates require atomic calendar version',async()=>{
  const d=db(ownerId),ref=doc(d,'academic_years','next');
  const value={title:'2027–2028',start:'2027-04-01',end:'2028-03-31',terms:['First Term'],status:'planning',updatedAt:serverTimestamp()};
  await assertFails(setDoc(ref,value));
  const batch=writeBatch(d);
  batch.set(ref,value);
  batch.set(doc(d,'academic_year_control','current'),{revision:1,yearId:'next',updatedAt:serverTimestamp()});
  await assertSucceeds(batch.commit());
  await assertFails(updateDoc(ref,{title:'Changed year',updatedAt:serverTimestamp()}));
});
test('assigned teacher reads curriculum, unrelated teacher cannot',async()=>{
  await assertSucceeds(getDoc(doc(db(teacherId),planPath)));
  await assertFails(getDoc(doc(db(otherId),planPath)));
});
test('parent can read published plans with verified current-class grant, not progress history',async()=>{
  const d=db(parentId);
  await assertSucceeds(setDoc(doc(d,'syllabus_parent_grants',parentId,'classes',c),{studentId:'child-a'}));
  await assertSucceeds(getDocs(query(collection(d,'syllabus_classes',c,'years',yearId,'plans'),where('published','==',true))));
  await assertFails(getDoc(doc(d,planPath+'/progress/current')));
  await assertFails(getDocs(collection(d,planPath+'/progress_history')));
});
test('progress update requires matching immutable history record',async()=>{
  const d=db(teacherId),ref=doc(d,planPath+'/progress/current');
  const next={completed:[],partial:{'topic-a':50},note:'Half taught',updatedBy:teacherId,updatedAt:serverTimestamp(),historyId:'h1'};
  await assertFails(setDoc(ref,next));
  const batch=writeBatch(d);
  batch.set(ref,next);
  batch.set(doc(d,planPath+'/progress_history/h1'),{before:{},after:next,createdBy:teacherId,createdAt:serverTimestamp()});
  await assertSucceeds(batch.commit());
  await assertFails(updateDoc(doc(d,planPath+'/progress_history/h1'),{createdBy:otherId}));
});
test('legacy reservation data is owner-only and immutable',async()=>{
  const d=db(ownerId),ref=doc(d,'assessment_legacy_keys','unique__example');
  await assertSucceeds(setDoc(ref,{kind:'test',sourceIds:['old-test'],sourceCount:1,duplicate:false,createdBy:ownerId,createdAt:serverTimestamp()}));
  await assertFails(getDoc(doc(db(teacherId),'assessment_legacy_keys','unique__example')));
  await assertFails(updateDoc(ref,{sourceCount:2}));
});

test('AI cloud vault is owner-only, requires encrypted envelope and monotonic revision',async()=>{
  const d=db(ownerId),ref=doc(d,'ai_credentials','vault');
  const record={version:1,salt:'AAAAAAAAAAAAAAAAAAAAAA==',nonce:'AAAAAAAAAAAAAAAA',ciphertext:'dGVzdA==',mac:'AAAAAAAAAAAAAAAAAAAAAA==',revision:1,updatedAt:serverTimestamp()};
  await assertFails(setDoc(ref,{apiKey:'fake-plaintext-key',updatedAt:serverTimestamp()}));
  await assertFails(setDoc(doc(db(teacherId),'ai_credentials','vault'),record));
  await assertSucceeds(setDoc(ref,record));
  await assertSucceeds(getDoc(ref));
  for(const uid of [teacherId,parentId,otherId]){
    await assertFails(getDoc(doc(db(uid),'ai_credentials','vault')));
  }
  await assertFails(getDocs(collection(d,'ai_credentials')));
  await assertFails(setDoc(ref,{...record,revision:1,updatedAt:serverTimestamp()}));
  await assertSucceeds(setDoc(ref,{...record,revision:2,updatedAt:serverTimestamp()}));
  await assertFails(updateDoc(ref,{apiKey:'fake-plaintext-key',revision:3,updatedAt:serverTimestamp()}));
});


test('weekly timetable reads are scoped to assigned teacher or verified child class',async()=>{
  const col='academic_years/'+yearId+'/timetable';
  const otherClass='grade-5-a';
  await env.withSecurityRulesDisabled(async context=>{
    const d=context.firestore();
    for(const [id,staffId,classId,day] of [['own','staff-a',c,1],['classmate','staff-b',c,2],['other','staff-b',otherClass,5]]){
      await setDoc(doc(d,col,id),{staffId,classId,subjectId:s,subject:'Mathematics',className:classId,weekday:day,startMinute:480,endMinute:520,updatedAt:Timestamp.now()});
    }
  });
  const teacher=db(teacherId),parent=db(parentId);
  const own=await assertSucceeds(getDocs(query(collection(teacher,col),where('staffId','==','staff-a'))));
  assert.deepEqual(own.docs.map(d=>d.id),['own']);
  await assertFails(getDoc(doc(teacher,col,'classmate')));
  await assertFails(getDocs(collection(teacher,col)));
  await assertFails(getDocs(query(collection(teacher,col),where('staffId','==','staff-b'))));
  await assertSucceeds(setDoc(doc(parent,'syllabus_parent_grants',parentId,'classes',c),{studentId:'child-a'}));
  const child=await assertSucceeds(getDocs(query(collection(parent,col),where('classId','==',c))));
  assert.deepEqual(child.docs.map(d=>d.id).sort(),['classmate','own']);
  await assertFails(getDoc(doc(parent,col,'other')));
  await assertFails(getDocs(query(collection(parent,col),where('classId','==',otherClass))));
  await assertFails(getDocs(collection(parent,col)));
  await env.withSecurityRulesDisabled(async context=>{
    await updateDoc(doc(context.firestore(),'students','child-a'),{classId:otherClass});
  });
  await assertFails(getDocs(query(collection(parent,col),where('classId','==',c))));
});
