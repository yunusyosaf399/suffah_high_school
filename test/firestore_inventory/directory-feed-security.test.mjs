import {readFileSync} from 'node:fs';
import {test} from 'node:test';
import {initializeTestEnvironment,assertFails,assertSucceeds} from '@firebase/rules-unit-testing';
import {doc,setDoc,updateDoc,getDoc} from 'firebase/firestore';

test('disabled feeds preserve authorized writes; enabled feeds block legacy writes and client tampering',async()=>{
 const env=await initializeTestEnvironment({projectId:'demo-suffah-inventory',firestore:{host:'127.0.0.1',port:8080,rules:readFileSync('../../firestore.rules','utf8')}});
 try {
  await env.clearFirestore();
  const owner=env.authenticatedContext('tQt6vca2zuagZipvknBwcmSRcrc2').firestore();
  const seed=async(enabled)=>env.withSecurityRulesDisabled(async ctx=>{
   const db=ctx.firestore();
   for(const name of ['classes','students','staff'])await setDoc(doc(db,'school_sync_feeds',name),{enabled});
  });
  const klass=doc(owner,'classes','c1'),student=doc(owner,'students','S1'),staff=doc(owner,'staff','T1');
  await seed(false);
  await assertSucceeds(setDoc(klass,{name:'Class 1',active:true}));
  await assertSucceeds(setDoc(student,{admissionNo:'S1',rollNo:'12345',status:'draft'}));
  await assertSucceeds(setDoc(staff,{staffNo:'T1',active:true,roleType:'teacher',fullName:'Teacher',phone:'123',createdAt:1}));
  await seed(true);
  await assertFails(updateDoc(klass,{active:false}));
  await assertFails(updateDoc(student,{fullName:'Changed'}));
  // Existing private file metadata and guardian contact saves cannot
  // alter the allowlisted feed projection or bypass identity protections.
  await assertSucceeds(updateDoc(student,{details:{guardian:{email:'guardian@example.invalid'}},guardianEmail:'guardian@example.invalid'}));
  await assertSucceeds(updateDoc(student,{attachments:{},photoPath:''}));
  await assertFails(updateDoc(student,{details:{},classId:'c2'}));
  await assertFails(updateDoc(student,{rollNo:'54321',attachments:{}}));
  await assertFails(updateDoc(student,{parentUids:['untrusted']}));
  const stranger=env.authenticatedContext('untrusted').firestore();
  await assertFails(updateDoc(doc(stranger,'students','S1'),{attachments:{}}));
  await assertFails(updateDoc(staff,{fullName:'Changed'}));
  await assertFails(setDoc(doc(owner,'classes','c2'),{name:'Class 2'}));
  await assertFails(setDoc(doc(owner,'students','S2'),{admissionNo:'S2',rollNo:'12346',status:'draft'}));
  await assertFails(setDoc(doc(owner,'staff','T2'),{staffNo:'T2',active:true,roleType:'teacher',fullName:'Teacher',phone:'123'}));
  await assertFails(updateDoc(doc(owner,'school_sync_feeds','students'),{enabled:false}));
  await assertFails(getDoc(doc(owner,'school_sync_feeds','students')));
  await seed(false);
  await assertSucceeds(updateDoc(klass,{active:false}));
  await assertSucceeds(updateDoc(student,{fullName:'Changed'}));
  await assertSucceeds(updateDoc(staff,{fullName:'Changed'}));
 }finally{await env.cleanup();}
});
